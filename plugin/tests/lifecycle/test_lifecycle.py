from __future__ import annotations

import asyncio
import pathlib
from typing import TYPE_CHECKING, Any

import pytest

import apollo_plugin
from apollo_plugin import config as plugin_config
from apollo_plugin.lifecycle import domain
from apollo_plugin.relay import domain as relay_domain

if TYPE_CHECKING:
    import argparse
    from collections.abc import Callable


class FakeLifecycleRegistrar:
    def __init__(self) -> None:
        self.unload_handlers: list[Callable[[], None]] = []

    def register_unload_handler(self, callback: Callable[[], None]) -> None:
        self.unload_handlers.append(callback)


class FakeHermesContext:
    def __init__(self) -> None:
        self.unload_callbacks: list[Callable[[], None]] = []
        self.registered_platforms: list[dict[str, Any]] = []
        self.registered_cli_commands: list[dict[str, Any]] = []
        self.registered_hooks: list[tuple[str, Callable[..., object]]] = []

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


class TestRegister:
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
        ]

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
