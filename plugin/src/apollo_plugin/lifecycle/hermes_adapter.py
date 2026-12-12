from __future__ import annotations

import dataclasses
import importlib
import pathlib
from typing import TYPE_CHECKING, Protocol

from apollo_plugin import cli as apollo_cli
from apollo_plugin import config as plugin_config

if TYPE_CHECKING:
    import argparse
    from collections.abc import Callable

    from apollo_plugin.lifecycle import domain as lifecycle_domain
    from apollo_plugin.pairing import cli_adapter as pairing_cli
    from apollo_plugin.pairing import domain as pairing_domain
    from apollo_plugin.status import cli_adapter as status_cli

DEFAULT_FALLBACK_HERMES_HOME = pathlib.Path.home() / ".hermes"
_REQUIRED_DEPENDENCIES: tuple[tuple[str, str], ...] = (
    ("cryptography", "cryptography"),
    ("jsonrpcclient", "jsonrpcclient"),
    ("jsonrpcserver", "jsonrpcserver"),
    ("noise.connection", "noiseprotocol"),
    ("pydantic", "pydantic"),
    ("qrcode", "qrcode"),
    ("websockets", "websockets"),
)


class HermesPluginContext(Protocol):
    def on_unload(self, callback: Callable[[], None]) -> object: ...

    def register_platform(
        self,
        *,
        name: str,
        label: str,
        adapter_factory: Callable[[object], object],
        check_fn: Callable[[], bool],
        **entry_kwargs: object,
    ) -> object: ...

    def register_cli_command(
        self,
        name: str,
        help_text: str,
        /,
        setup_fn: Callable[[argparse.ArgumentParser], None],
        handler_fn: Callable[[object], object] | None = None,
        description: str = "",
    ) -> object: ...


@dataclasses.dataclass(frozen=True)
class HermesSurfaces:
    runtime_config: plugin_config.PluginRuntimeConfig
    session_factory: Callable[[], lifecycle_domain.ApolloGatewaySession]
    status_reporter_factory: Callable[[], status_cli.StatusReporter]
    pairing_controller_factory: Callable[[], pairing_cli.PairingCliController]
    qr_renderer: pairing_domain.QrCodeRenderer


def default_hermes_home() -> pathlib.Path:
    try:
        hermes_constants = importlib.import_module("hermes_constants")
    except ImportError:
        return DEFAULT_FALLBACK_HERMES_HOME

    get_home = getattr(hermes_constants, "get_hermes_home", None)
    if not callable(get_home):
        return DEFAULT_FALLBACK_HERMES_HOME

    resolved = get_home()
    if isinstance(resolved, (str, pathlib.Path)):
        return pathlib.Path(resolved)
    return DEFAULT_FALLBACK_HERMES_HOME


def check_platform_dependencies() -> bool:
    try:
        for module_name, _ in _REQUIRED_DEPENDENCIES:
            importlib.import_module(module_name)
    except ImportError:
        return False
    return True


def _platform_install_hint() -> str:
    package_names = ", ".join(package for _, package in _REQUIRED_DEPENDENCIES)
    return f"Install apollo-plugin dependencies ({package_names})"


def _extract_relay_url_override(platform_config: object) -> str | None:
    extra = getattr(platform_config, "extra", None)
    if not isinstance(extra, dict):
        return None
    candidate = extra.get("relay_url")
    return candidate if isinstance(candidate, str) else None


def _create_platform_adapter(
    platform_config: object,
    session_factory: Callable[[], lifecycle_domain.ApolloGatewaySession],
) -> object:
    base_module = importlib.import_module("gateway.platforms.base")
    config_module = importlib.import_module("gateway.config")
    base_adapter_cls = base_module.BasePlatformAdapter
    send_result_cls = base_module.SendResult
    platform_enum = config_module.Platform

    session = session_factory()
    relay_url_override = _extract_relay_url_override(platform_config)

    class _ApolloPlatformAdapter(base_adapter_cls):
        def __init__(self) -> None:
            super().__init__(platform_config, platform_enum(plugin_config.PLUGIN_NAME))

        async def connect(self, *, is_reconnect: bool = False) -> bool:
            del is_reconnect
            connected = await session.connect(relay_url_override)
            self._running = connected
            return connected

        async def disconnect(self) -> None:
            await session.disconnect()
            self._running = False

        async def send(
            self,
            chat_id: str,
            content: str,
            reply_to: str | None = None,
            metadata: dict[str, object] | None = None,
        ) -> object:
            del chat_id, content, reply_to, metadata
            return send_result_cls(
                success=False,
                error="Apollo messaging is not implemented yet",
            )

        async def get_chat_info(self, chat_id: str) -> dict[str, object]:
            return {"name": chat_id, "type": "dm"}

    return _ApolloPlatformAdapter()


def register_hermes_surfaces(
    ctx: HermesPluginContext,
    surfaces: HermesSurfaces,
) -> None:
    def _validate_config(platform_config: object) -> bool:
        override = _extract_relay_url_override(platform_config)
        if override is not None:
            return plugin_config.try_parse_relay_config(override) is not None
        return surfaces.runtime_config.relay_config is not None

    def _env_enablement() -> dict[str, str] | None:
        if surfaces.runtime_config.relay_url is None:
            return None
        return {"relay_url": surfaces.runtime_config.relay_url}

    ctx.register_platform(
        name=plugin_config.PLUGIN_NAME,
        label="Apollo",
        adapter_factory=lambda cfg: _create_platform_adapter(
            cfg,
            surfaces.session_factory,
        ),
        check_fn=check_platform_dependencies,
        validate_config=_validate_config,
        is_connected=_validate_config,
        required_env=[plugin_config.APOLLO_RELAY_URL_ENV],
        install_hint=_platform_install_hint(),
        env_enablement_fn=_env_enablement,
        emoji="🚀",
    )

    ctx.register_cli_command(
        plugin_config.PLUGIN_NAME,
        "Manage the Apollo mobile gateway",
        setup_fn=lambda parser: apollo_cli.configure_apollo_parser(
            parser,
            status_reporter_factory=surfaces.status_reporter_factory,
            pairing_controller_factory=surfaces.pairing_controller_factory,
            qr_renderer=surfaces.qr_renderer,
        ),
    )


class HermesLifecycleAdapter:
    def __init__(self, ctx: HermesPluginContext) -> None:
        self._ctx = ctx

    def register_unload_handler(self, callback: Callable[[], None]) -> None:
        self._ctx.on_unload(callback)
