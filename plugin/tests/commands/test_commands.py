from __future__ import annotations

import asyncio
import dataclasses
import json
import types

import jsonrpcserver
import pytest

from apollo_plugin.commands import domain as commands_domain
from apollo_plugin.commands import hermes_adapter as commands_hermes
from apollo_plugin.commands import rpc_adapter as commands_rpc
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import jsonrpc_adapter, upload_buffer


class _FakeCatalog:
    def __init__(self, commands: list[commands_domain.SlashCommand]) -> None:
        self._commands = commands

    def list_commands(self) -> tuple[commands_domain.SlashCommand, ...]:
        return tuple(self._commands)


@dataclasses.dataclass(frozen=True)
class _FakeCommandDef:
    name: str
    description: str
    category: str = "Session"
    aliases: tuple[str, ...] = ()
    args_hint: str = ""
    subcommands: tuple[str, ...] = ()
    cli_only: bool = False
    gateway_config_gate: str | None = None
    localized_description: str | None = None

    def describe(self) -> str:
        return (
            self.localized_description
            if self.localized_description is not None
            else self.description
        )


class TestCommandRegistryService:
    def test_should_normalize_deduplicate_and_preserve_order(self) -> None:
        service = commands_domain.CommandRegistryService(
            catalog=_FakeCatalog(
                [
                    commands_domain.SlashCommand(
                        name=" /Model ",
                        description="  Switch model — Claude & GPT 🚀  ",
                        aliases=("m", "/M", "model", ""),
                        args_hint=" [provider:model] ",
                        category=" Configuration ",
                        subcommands=("--global", " --global ", ""),
                    ),
                    commands_domain.SlashCommand(
                        name="model",
                        description="Duplicate should be ignored",
                    ),
                    commands_domain.SlashCommand(
                        name="   ",
                        description="Empty name ignored",
                    ),
                    commands_domain.SlashCommand(
                        name="empty-desc",
                        description="   ",
                    ),
                    commands_domain.SlashCommand(
                        name="new",
                        description="Start a new session",
                        aliases=("reset",),
                        args_hint="   ",
                        category="",
                    ),
                ],
            ),
        )

        result = service.list_commands()

        assert result == (
            commands_domain.SlashCommand(
                name="model",
                description="Switch model — Claude & GPT 🚀",
                aliases=("m",),
                args_hint="[provider:model]",
                category="Configuration",
                subcommands=("--global",),
            ),
            commands_domain.SlashCommand(
                name="new",
                description="Start a new session",
                aliases=("reset",),
                args_hint=None,
                category=None,
                subcommands=(),
            ),
        )


class TestHermesCommandRegistryAdapter:
    def test_should_filter_cli_only_apply_config_gates_and_include_plugin_commands(
        self,
    ) -> None:
        registry = [
            _FakeCommandDef(
                name="model",
                description="English fallback",
                localized_description="Switch model (localized)",
                category="Configuration",
                args_hint="[provider:model]",
            ),
            _FakeCommandDef(
                name="quit",
                description="Exit CLI",
                cli_only=True,
            ),
            _FakeCommandDef(
                name="gated",
                description="Enabled via config gate",
                category="Tools & Skills",
                cli_only=True,
                gateway_config_gate="features.gated",
            ),
            _FakeCommandDef(
                name="reload",
                description="Reload MCP or skills",
                category="Session",
                subcommands=("mcp", "skills"),
            ),
        ]

        def _is_available(cmd: object, overrides: set[str] | None) -> bool:
            if not getattr(cmd, "cli_only", False):
                return True
            return getattr(cmd, "name", "") in (overrides or set())

        adapter = commands_hermes.HermesCommandRegistryAdapter(
            symbols=commands_hermes.HermesCommandSymbols(
                command_registry=registry,
                is_gateway_available=_is_available,
                resolve_config_gates=lambda: {"gated"},
                iter_plugin_command_entries=lambda: [
                    ("apollo", "Manage Apollo mobile bridge", "[pair|status]"),
                    ("", "ignored", ""),
                ],
                category_label=lambda cat: f"Cat:{cat}",
            ),
        )

        commands = adapter.list_commands()

        assert commands == (
            commands_domain.SlashCommand(
                name="model",
                description="Switch model (localized)",
                aliases=(),
                args_hint="[provider:model]",
                category="Cat:Configuration",
                subcommands=(),
            ),
            commands_domain.SlashCommand(
                name="gated",
                description="Enabled via config gate",
                aliases=(),
                args_hint=None,
                category="Cat:Tools & Skills",
                subcommands=(),
            ),
            commands_domain.SlashCommand(
                name="reload",
                description="Reload MCP or skills",
                aliases=(),
                args_hint=None,
                category="Cat:Session",
                subcommands=("mcp", "skills"),
            ),
            commands_domain.SlashCommand(
                name="apollo",
                description="Manage Apollo mobile bridge",
                aliases=(),
                args_hint="[pair|status]",
                category="Cat:Plugins",
                subcommands=(),
            ),
        )

    def test_should_fall_back_gracefully_when_hermes_helpers_raise(self) -> None:
        raw_cmd = types.SimpleNamespace(
            name="status",
            description="Show status",
            category="Info",
            aliases=(),
            args_hint="",
            subcommands=(),
        )

        def _raise_gates() -> set[str]:
            msg = "unavailable"
            raise RuntimeError(msg)

        def _raise_plugins() -> list[tuple[str, str, str]]:
            msg = "unavailable"
            raise RuntimeError(msg)

        def _raise_category(_category: str) -> str:
            msg = "unavailable"
            raise RuntimeError(msg)

        adapter = commands_hermes.HermesCommandRegistryAdapter(
            symbols=commands_hermes.HermesCommandSymbols(
                command_registry=[raw_cmd],
                is_gateway_available=lambda _cmd, _ov: True,
                resolve_config_gates=_raise_gates,
                iter_plugin_command_entries=_raise_plugins,
                category_label=_raise_category,
            ),
        )

        commands = adapter.list_commands()

        assert commands == (
            commands_domain.SlashCommand(
                name="status",
                description="Show status",
                aliases=(),
                args_hint=None,
                category="Info",
                subcommands=(),
            ),
        )


class TestCommandsRpcAdapter:
    def test_should_return_unauthorized_when_commands_handler_is_absent(
        self,
    ) -> None:
        async def _scenario() -> None:
            rpc_service = rpc_domain.CoreRpcService(plugin_version="0.1.0")

            with pytest.raises(rpc_domain.UnauthorizedError):
                await rpc_service.handle_commands(rpc_domain.CommandsRequest())

        asyncio.run(_scenario())

    def test_should_serve_commands_over_jsonrpc_method(self) -> None:
        async def _scenario() -> None:
            command_service = commands_domain.CommandRegistryService(
                catalog=_FakeCatalog(
                    [
                        commands_domain.SlashCommand(
                            name="new",
                            description="Start a new session",
                            aliases=("reset",),
                            args_hint="[name]",
                            category="Session",
                        ),
                        commands_domain.SlashCommand(
                            name="reasoning",
                            description="Configure reasoning effort",
                            category="Configuration",
                            subcommands=("none", "low", "medium", "high"),
                        ),
                    ],
                ),
            )
            rpc_service = rpc_domain.CoreRpcService(
                plugin_version="0.1.0",
                handlers=rpc_domain.RpcHandlers(
                    commands_handler=commands_rpc.CommandsRpcAdapter(
                        command_service=command_service,
                    ),
                ),
            )
            methods = jsonrpc_adapter.build_rpc_methods(
                rpc_service, upload_buffer.UploadBuffer()
            )
            raw_reply = await jsonrpcserver.async_dispatch(
                json.dumps(
                    {
                        "jsonrpc": "2.0",
                        "id": 1,
                        "method": rpc_domain.METHOD_COMMANDS,
                        "params": {},
                    },
                ),
                methods=methods,
            )

            assert json.loads(raw_reply) == {
                "jsonrpc": "2.0",
                "id": 1,
                "result": {
                    "commands": [
                        {
                            "name": "new",
                            "description": "Start a new session",
                            "aliases": ["reset"],
                            "args_hint": "[name]",
                            "category": "Session",
                            "subcommands": [],
                        },
                        {
                            "name": "reasoning",
                            "description": "Configure reasoning effort",
                            "aliases": [],
                            "args_hint": None,
                            "category": "Configuration",
                            "subcommands": ["none", "low", "medium", "high"],
                        },
                    ],
                },
            }

        asyncio.run(_scenario())
