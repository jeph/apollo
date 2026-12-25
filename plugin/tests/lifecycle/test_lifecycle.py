from __future__ import annotations

import asyncio
import concurrent.futures
import importlib.util
import inspect
import json
import os
import pathlib
import sys
import types
from typing import TYPE_CHECKING, Any

import pytest
from tests.chat import hermes_store

import apollo_plugin
from apollo_plugin import config as plugin_config
from apollo_plugin.chat import activity, hermes_turn_hooks
from apollo_plugin.lifecycle import domain, hermes_api
from apollo_plugin.phone import domain as phone_domain
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.screen import domain as screen_domain

if TYPE_CHECKING:
    import argparse
    from collections.abc import Callable

    from apollo_plugin.shared import session_requests


class FakeLifecycleRegistrar:
    def __init__(self) -> None:
        self.unload_handlers: list[Callable[[], None]] = []

    def register_unload_handler(self, callback: Callable[[], None]) -> None:
        self.unload_handlers.append(callback)


class FakeHermesContext:
    def __init__(self) -> None:
        self.settings: dict[str, object] = {}
        self.unload_callbacks: list[Callable[[], None]] = []
        self.registered_platforms: list[dict[str, Any]] = []
        self.registered_cli_commands: list[dict[str, Any]] = []
        self.registered_hooks: list[tuple[str, Callable[..., object]]] = []
        self.platform_handlers: list[tuple[str, Callable[[object, Any], object]]] = []
        self.registered_tools: list[dict[str, Any]] = []

    def get_config(self, key: str) -> object:
        return self.settings.get(key)

    def on_unload(self, callback: Callable[[], None]) -> object:
        self.unload_callbacks.append(callback)
        return callback

    def register_platform(
        self,
        *,
        name: str,
        label: str,
        adapter_factory: Callable[[object], object],
        check_fn: Callable[[], bool],
        **entry_kwargs: object,
    ) -> object:
        record: dict[str, object] = {
            "name": name,
            "label": label,
            "adapter_factory": adapter_factory,
            "check_fn": check_fn,
            **entry_kwargs,
        }
        self.registered_platforms.append(record)
        return record

    def register_cli_command(
        self,
        name: str,
        help_text: str,
        /,
        setup_fn: Callable[[argparse.ArgumentParser], None],
        handler_fn: Callable[[Any], Any] | None = None,
        description: str = "",
    ) -> object:
        record = {
            "name": name,
            "help": help_text,
            "setup_fn": setup_fn,
            "handler_fn": handler_fn,
            "description": description,
        }
        self.registered_cli_commands.append(record)
        return record

    def register_hook(
        self,
        hook_name: str,
        callback: Callable[..., object],
    ) -> object:
        record = (hook_name, callback)
        self.registered_hooks.append(record)
        return record

    def register_platform_handler(
        self,
        platform: str,
        factory: Callable[[object, Any], object],
    ) -> object:
        self.platform_handlers.append((platform, factory))
        return factory

    def register_tool(
        self,
        *,
        name: str,
        toolset: str,
        schema: dict[str, object],
        handler: Callable[[object], object],
        **options: object,
    ) -> object:
        record = {
            "name": name,
            "toolset": toolset,
            "schema": schema,
            "handler": handler,
            **options,
        }
        self.registered_tools.append(record)
        return record

    def wire_adapter(self, platform: str, adapter: object) -> None:
        for name, factory in self.platform_handlers:
            if name == platform:
                factory(None, adapter)


class TestPluginLifecycle:
    def test_should_start_inactive_before_activation(self) -> None:
        metadata = domain.PluginMetadata(name="sample", version="1.2.3")
        lifecycle = domain.PluginLifecycle(metadata)
        expected = domain.RegistrationStatus(
            plugin_name="sample",
            version="1.2.3",
            active=False,
        )

        actual = lifecycle.status()

        assert actual == expected

    def test_should_become_active_and_register_unload_handler(self) -> None:
        metadata = domain.PluginMetadata(name="sample", version="1.2.3")
        lifecycle = domain.PluginLifecycle(metadata)
        registrar = FakeLifecycleRegistrar()
        expected = domain.RegistrationStatus(
            plugin_name="sample",
            version="1.2.3",
            active=True,
        )

        actual = lifecycle.activate(registrar)

        assert actual == expected
        assert registrar.unload_handlers == [lifecycle.deactivate]

    def test_should_become_inactive_when_unload_handler_runs(self) -> None:
        metadata = domain.PluginMetadata(name="sample", version="1.2.3")
        lifecycle = domain.PluginLifecycle(metadata)
        registrar = FakeLifecycleRegistrar()
        lifecycle.activate(registrar)
        expected = domain.RegistrationStatus(
            plugin_name="sample",
            version="1.2.3",
            active=False,
        )

        for handler in registrar.unload_handlers:
            handler()

        assert lifecycle.status() == expected


@pytest.fixture
def hermes_modules(
    monkeypatch: pytest.MonkeyPatch, tmp_path: pathlib.Path
) -> dict[str, types.ModuleType]:
    modules: dict[str, types.ModuleType] = {}

    def install(name: str, **attributes: object) -> None:
        module = types.ModuleType(name)
        vars(module).update(attributes)
        modules[name] = module
        monkeypatch.setitem(sys.modules, name, module)

    def unexpected(*_args: object, **_kwargs: object) -> None:
        pytest.fail("Registration must not open storage or start a gateway")

    install(
        "hermes_cli.version_info",
        get_version_info=lambda: types.SimpleNamespace(base_version="1.0.0"),
    )
    install(
        "hermes_cli.commands",
        CommandDef=types.SimpleNamespace(describe=unexpected),
        COMMAND_REGISTRY=[],
        _is_gateway_available=unexpected,
        _resolve_config_gates=unexpected,
        _iter_plugin_command_entries=unexpected,
    )
    install(
        "persistence_assembly",
        open_persistence_reader=unexpected,
        open_persistence=unexpected,
        profile_scope=unexpected,
    )
    install(
        "persistence.conversation.sessions",
        SessionRepository=types.SimpleNamespace(
            list_gateway_sessions=unexpected,
            list_sessions=unexpected,
            get=unexpected,
            set_title=unexpected,
            delete=unexpected,
        ),
        SessionQuery=hermes_store.Query,
        SessionWindow=hermes_store.Window,
        SessionListEntry=hermes_store.Entry,
        SessionRecencyEntry=hermes_store.Entry,
    )
    install("gateway.session_ingress_media", native_inputs_root=unexpected)
    install("hermes_constants", get_hermes_home=lambda: tmp_path)
    install(
        "plugins.plugin_storage",
        plugin_data_dir=lambda name: tmp_path / "plugin-data" / name,
    )
    return modules


@pytest.mark.usefixtures("hermes_modules")
class TestRegister:
    @pytest.mark.parametrize("release", ["0.9.9", "1.0.0rc1", "unknown"])
    def test_should_reject_unsupported_hermes_before_registration(
        self, hermes_modules: dict[str, types.ModuleType], release: str
    ) -> None:
        ctx = FakeHermesContext()
        vars(hermes_modules["hermes_cli.version_info"])["get_version_info"] = lambda: (
            types.SimpleNamespace(base_version=release)
        )
        with pytest.raises(
            hermes_api.UnsupportedHermesError, match=r"requires Hermes 1\.0\.0"
        ):
            apollo_plugin.register(ctx)
        assert not ctx.unload_callbacks
        assert not ctx.registered_platforms

    @pytest.mark.parametrize(
        ("module", "capability"),
        [
            ("persistence.conversation.sessions", "SessionRepository.set_title"),
            ("persistence.conversation.sessions", "SessionQuery"),
            ("gateway.session_ingress_media", "native_inputs_root"),
            ("hermes_cli.commands", "CommandDef.describe"),
        ],
    )
    def test_should_name_the_missing_hermes_capability_before_registration(
        self, hermes_modules: dict[str, types.ModuleType], module: str, capability: str
    ) -> None:
        ctx = FakeHermesContext()
        owner, _, name = capability.rpartition(".")
        target = hermes_modules[module]
        delattr(getattr(target, owner) if owner else target, name)
        with pytest.raises(hermes_api.UnsupportedHermesError) as error:
            apollo_plugin.register(ctx)
        assert capability in str(error.value)
        assert not ctx.registered_hooks
        assert not ctx.registered_platforms

    def test_should_register_apollo_plugin_platform_and_cli_command(self) -> None:
        ctx = FakeHermesContext()
        expected = domain.RegistrationStatus(
            plugin_name="apollo",
            version="0.1.0",
            active=True,
        )

        actual = apollo_plugin.register(ctx)

        assert actual == expected
        assert len(ctx.unload_callbacks) == 1
        assert len(ctx.registered_platforms) == 1
        assert ctx.registered_platforms[0]["name"] == "apollo"
        assert ctx.registered_platforms[0]["required_env"] == ["APOLLO_RELAY_URL"]
        assert len(ctx.registered_cli_commands) == 1
        assert ctx.registered_cli_commands[0]["name"] == "apollo"
        assert [name for name, _ in ctx.registered_hooks] == [
            "on_stream_delta",
            "on_stream_end",
            "api_request_error",
            "pre_api_request",
            "post_api_request",
            "on_interim_message",
            "on_tool_start",
            "post_tool_call",
            "pre_llm_call",
            "pre_llm_call",
        ]

    def test_should_send_tool_activity_to_the_connected_adapter_after_a_reload(
        self,
    ) -> None:
        async def exercise() -> list[tuple[str, activity.ToolStartInput]]:
            tool_starts: list[tuple[str, activity.ToolStartInput]] = []
            sink: Any = types.SimpleNamespace(
                on_tool_start=lambda *call: tool_starts.append(call)
            )
            connected_bridge = hermes_turn_hooks.HermesTurnHookBridge(
                session_env_reader={
                    "HERMES_SESSION_PLATFORM": "apollo",
                    "HERMES_SESSION_CHAT_ID": "conv-1",
                }.get
            )
            connected_bridge.bind(asyncio.get_running_loop(), sink)
            connected_adapter = types.SimpleNamespace(turn_hook_bridge=connected_bridge)
            reloaded = FakeHermesContext()
            apollo_plugin.register(reloaded)

            reloaded.wire_adapter("apollo", connected_adapter)
            dict(reloaded.registered_hooks)["on_tool_start"](
                tool_name="mcp__notes__search",
                tool_call_id="call-1",
                turn_id="turn-1",
                args={"query": "重庆"},
            )
            await asyncio.sleep(0)
            return tool_starts

        assert asyncio.run(exercise()) == [
            (
                "conv-1",
                activity.ToolStartInput(
                    tool_name="mcp__notes__search",
                    tool_call_id="call-1",
                    arguments='{"query": "重庆"}',
                    turn_id="turn-1",
                ),
            )
        ]

    def test_should_always_offer_the_phone_tools_only_in_apollo_chats_by_default(
        self,
    ) -> None:
        ctx = FakeHermesContext()

        apollo_plugin.register(ctx)

        assert [
            (tool["name"], tool["toolset"], tool["default_platforms"])
            for tool in ctx.registered_tools
            if "check_fn" not in tool
        ] == [
            ("look_at_screen", "apollo", ("apollo",)),
            ("phone_open_app", "apollo", ("apollo",)),
            ("phone_tap", "apollo", ("apollo",)),
            ("phone_type", "apollo", ("apollo",)),
            ("phone_scroll", "apollo", ("apollo",)),
            ("phone_swipe", "apollo", ("apollo",)),
            ("phone_press_key", "apollo", ("apollo",)),
            ("phone_perform_action", "apollo", ("apollo",)),
        ]

    def test_should_use_the_phone_of_the_connected_adapter_after_a_reload(
        self, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        monkeypatch.setenv("HERMES_SESSION_PLATFORM", "apollo")
        monkeypatch.setenv("HERMES_SESSION_CHAT_ID", "trip")
        for name, attributes in {
            "gateway.session_context": {
                "get_session_env": lambda key, _default: os.environ[key]
            },
            "tools.context": {"is_interrupted": lambda: False},
        }.items():
            module = types.ModuleType(name)
            vars(module).update(attributes)
            monkeypatch.setitem(sys.modules, name, module)
        looked_at: list[str] = []

        def look_at_screen(
            conversation_id: str, *, picture: bool
        ) -> concurrent.futures.Future[screen_domain.Look]:
            assert picture
            looked_at.append(conversation_id)
            look = concurrent.futures.Future[screen_domain.Look]()
            look.set_result(screen_domain.Failure(screen_domain.FailureReason.BLOCKED))
            return look

        actions: list[tuple[str, phone_domain.Action]] = []

        def control_phone(
            conversation_id: str,
            action: phone_domain.Action,
            _permit: session_requests.SendPermit,
        ) -> concurrent.futures.Future[phone_domain.Report]:
            actions.append((conversation_id, action))
            done = concurrent.futures.Future[phone_domain.Report]()
            done.set_result(phone_domain.Report(app="Maps"))
            return done

        connected_adapter = types.SimpleNamespace(
            turn_hook_bridge=hermes_turn_hooks.HermesTurnHookBridge(),
            look_at_screen=look_at_screen,
            control_phone=control_phone,
        )
        reloaded = FakeHermesContext()
        apollo_plugin.register(reloaded)

        reloaded.wire_adapter("apollo", connected_adapter)
        handlers = {tool["name"]: tool["handler"] for tool in reloaded.registered_tools}
        look = handlers["look_at_screen"]({})
        opened = handlers["phone_open_app"]({"app": "Maps"})

        assert looked_at == ["trip"]
        assert "hides its contents" in json.loads(look)["error"]
        assert actions == [("trip", phone_domain.OpenApp("Maps"))]
        assert json.loads(opened)["app"] == "Maps"

    def test_should_route_hermes_home_delivery_to_the_inbox(
        self,
        monkeypatch: pytest.MonkeyPatch,
        tmp_path: pathlib.Path,
    ) -> None:
        monkeypatch.setenv("APOLLO_DATA_DIR", str(tmp_path))
        monkeypatch.setenv("APOLLO_RELAY_URL", "wss://relay.example.com/")
        ctx = FakeHermesContext()

        apollo_plugin.register(ctx)
        platform = ctx.registered_platforms[0]

        assert platform["env_enablement_fn"]() == {
            "relay_url": "wss://relay.example.com",
            "home_channel": {"chat_id": "inbox", "name": "Inbox"},
        }
        assert platform["cron_deliver_env_var"] == "APOLLO_HOME_CHANNEL"
        assert asyncio.run(
            platform["standalone_sender_fn"](object(), "inbox", "Reminder"),
        ) == {"success": True, "message_id": "1"}


class TestInstalledPluginFolder:
    def test_should_make_signed_in_requests_from_its_own_file(
        self, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        callers: list[str] = []

        def credentialed_provider_request(*_args: object, **_kwargs: object) -> None:
            callers.append(inspect.stack()[1].filename)

        module = types.ModuleType("hermes_cli.plugin_provider_requests")
        vars(module).update(credentialed_provider_request=credentialed_provider_request)
        monkeypatch.setitem(sys.modules, module.__name__, module)
        monkeypatch.setattr(
            apollo_plugin,
            "register",
            lambda _ctx, *, request_signed_in: request_signed_in("openai-codex"),
        )
        entry = pathlib.Path(__file__).parents[2] / "__init__.py"
        spec = importlib.util.spec_from_file_location("hermes_plugins.apollo", entry)
        assert spec is not None
        assert spec.loader is not None
        plugin = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(plugin)

        plugin.register(FakeHermesContext())

        assert callers == [str(entry)]


class TestRuntimeConfig:
    def test_should_preserve_connection_limits_on_a_hermes_url_override(self) -> None:
        runtime = plugin_config.resolve_runtime_config(
            {
                "APOLLO_RELAY_URL": "wss://default.example.com",
                "APOLLO_PLUGIN_MAX_DATA_SESSIONS": "2",
                "APOLLO_PLUGIN_MAX_PENDING_PUSHES": "3",
                "APOLLO_PLUGIN_WS_MAX_QUEUE": "5",
                "APOLLO_PLUGIN_PROOF_TIMEOUT_SECONDS": "0.25",
                "APOLLO_PLUGIN_NOISE_HANDSHAKE_TIMEOUT_SECONDS": "1.5",
                "APOLLO_PLUGIN_READ_TIMEOUT_SECONDS": "7",
                "APOLLO_PLUGIN_PING_INTERVAL_SECONDS": "2",
            },
            pathlib.Path("/opt/hermes"),
        )
        expected = relay_domain.RelayLimits(
            max_data_sessions=2,
            max_pending_pushes=3,
            ws_max_queue=5,
            proof_timeout_seconds=0.25,
            noise_handshake_timeout_seconds=1.5,
            read_timeout_seconds=7,
            ping_interval_seconds=2,
        )

        assert runtime.relay_config == relay_domain.RelayConfig(
            "wss://default.example.com", limits=expected
        )
        override = runtime.relay_for("wss://override.example.com")
        assert override == relay_domain.RelayConfig(
            "wss://override.example.com", limits=expected
        )

    @pytest.mark.parametrize(
        "env",
        [
            {"APOLLO_PLUGIN_MAX_DATA_SESSIONS": "0"},
            {"APOLLO_PLUGIN_MAX_PENDING_PUSHES": "1.5"},
            {"APOLLO_PLUGIN_PROOF_TIMEOUT_SECONDS": "nan"},
            {"APOLLO_PLUGIN_NOISE_HANDSHAKE_TIMEOUT_SECONDS": "inf"},
            {"APOLLO_PLUGIN_CLOSE_TIMEOUT_SECONDS": "-1"},
            {
                "APOLLO_PLUGIN_READ_TIMEOUT_SECONDS": "3",
                "APOLLO_PLUGIN_PING_INTERVAL_SECONDS": "3",
            },
        ],
    )
    def test_should_reject_invalid_connection_limits(self, env: dict[str, str]) -> None:
        with pytest.raises(relay_domain.RelayConfigError):
            plugin_config.resolve_runtime_config(env, pathlib.Path("/opt/hermes"))

    @pytest.mark.parametrize(
        ("raw", "expected"), [("  open sesame\n", "open sesame"), ("  ", None)]
    )
    def test_should_use_the_relay_password_for_default_and_override_urls(
        self, raw: str, expected: str | None
    ) -> None:
        runtime = plugin_config.resolve_runtime_config(
            {
                "APOLLO_RELAY_URL": "wss://default.example.com",
                "APOLLO_RELAY_PASSWORD": raw,
            },
            pathlib.Path("/opt/hermes"),
        )

        assert runtime.relay_config == relay_domain.RelayConfig(
            "wss://default.example.com", relay_password=expected
        )
        assert runtime.relay_for(
            "wss://override.example.com"
        ) == relay_domain.RelayConfig(
            "wss://override.example.com", relay_password=expected
        )
        assert "open sesame" not in repr(runtime)

    @pytest.mark.parametrize(
        ("url", "expected"),
        [
            (None, None),
            (" ", None),
            ("http://fake-voice", plugin_config.LiveDevAddress("fake-voice", 80)),
            (
                " http://127.0.0.1:8001/ ",
                plugin_config.LiveDevAddress("127.0.0.1", 8001),
            ),
        ],
    )
    def test_should_read_the_live_development_address(
        self, url: str | None, expected: plugin_config.LiveDevAddress | None
    ) -> None:
        env = {} if url is None else {"APOLLO_LIVE_DEV_URL": url}

        runtime = plugin_config.resolve_runtime_config(env, pathlib.Path("/opt/hermes"))

        assert runtime.live_dev_address == expected

    @pytest.mark.parametrize(
        "url",
        [
            "https://chatgpt.com",
            "fake-voice:8000",
            "http://",
            "http://user@fake-voice",
            "http://fake-voice/calls",
            "http://fake-voice?x=1",
            "http://fake-voice:port",
        ],
    )
    def test_should_reject_an_invalid_live_development_address(self, url: str) -> None:
        with pytest.raises(plugin_config.LiveConfigError):
            plugin_config.resolve_runtime_config(
                {"APOLLO_LIVE_DEV_URL": url}, pathlib.Path("/opt/hermes")
            )

    def test_should_require_explicit_development_opt_in_for_plaintext(self) -> None:
        home = pathlib.Path("/opt/default-hermes")
        env = {"APOLLO_RELAY_URL": "ws://relay:8080"}
        assert plugin_config.resolve_runtime_config(env, home).relay_url is None
        env["APOLLO_ALLOW_INSECURE_WS"] = "1"
        assert (
            plugin_config.resolve_runtime_config(env, home).relay_url
            == "ws://relay:8080"
        )

    def test_should_resolve_data_dir_under_hermes_home_when_not_overridden(
        self,
    ) -> None:
        default_home = pathlib.Path("/opt/default-hermes")
        resolved = plugin_config.resolve_runtime_config(
            {
                "HERMES_HOME": "/opt/custom-hermes",
                "APOLLO_RELAY_URL": "wss://relay.example.com/",
            },
            default_home,
        )

        assert resolved.data_dir == pathlib.Path(
            "/opt/custom-hermes/plugin-data/apollo"
        )
        assert resolved.relay_url == "wss://relay.example.com"
        assert resolved.secrets_path == pathlib.Path(
            "/opt/custom-hermes/plugin-data/apollo/secrets.json"
        )

    def test_should_prefer_explicit_apollo_data_dir_and_allow_missing_relay_url(
        self,
    ) -> None:
        default_home = pathlib.Path("/opt/default-hermes")
        resolved = plugin_config.resolve_runtime_config(
            {"APOLLO_DATA_DIR": "/var/lib/apollo-test"},
            default_home,
        )

        assert resolved.data_dir == pathlib.Path("/var/lib/apollo-test")
        assert resolved.relay_url is None
        assert resolved.relay_config is None
