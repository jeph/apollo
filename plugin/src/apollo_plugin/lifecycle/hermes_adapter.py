from __future__ import annotations

import dataclasses
import functools
import importlib
import pathlib
from typing import TYPE_CHECKING, Any, Protocol

from apollo_plugin import cli as apollo_cli
from apollo_plugin import config as plugin_config
from apollo_plugin.chat import (
    hermes_platform_adapter,
    hermes_platform_hint,
    hermes_turn_hooks,
)
from apollo_plugin.inbox import domain as inbox_domain
from apollo_plugin.live import hermes_notes as live_notes
from apollo_plugin.phone import hermes_tool as phone_tool
from apollo_plugin.screen import hermes_notes, tool_result
from apollo_plugin.screen import hermes_tool as screen_tool
from apollo_plugin.shared import hermes_tool

if TYPE_CHECKING:
    import argparse
    from collections.abc import Awaitable, Callable

    from apollo_plugin.chat import domain as chat_domain
    from apollo_plugin.pairing import cli_adapter as pairing_cli
    from apollo_plugin.pairing import domain as pairing_domain
    from apollo_plugin.status import cli_adapter as status_cli

DEFAULT_FALLBACK_HERMES_HOME = pathlib.Path.home() / ".hermes"
HOOK_ON_STREAM_DELTA = "on_stream_delta"
HOOK_ON_STREAM_END = "on_stream_end"
HOOK_API_REQUEST_ERROR = "api_request_error"
HOOK_PRE_LLM_CALL = "pre_llm_call"
HOOK_PRE_API_REQUEST = "pre_api_request"
HOOK_POST_API_REQUEST = "post_api_request"
HOOK_ON_INTERIM_MESSAGE = "on_interim_message"
HOOK_ON_TOOL_START = "on_tool_start"
HOOK_POST_TOOL_CALL = "post_tool_call"
_REQUIRED_DEPENDENCIES: tuple[tuple[str, str], ...] = (
    ("cryptography", "cryptography"),
    ("emoji", "emoji"),
    ("jsonrpcclient", "jsonrpcclient"),
    ("jsonrpcserver", "jsonrpcserver"),
    ("noise.connection", "noiseprotocol"),
    ("packaging", "packaging"),
    ("pydantic", "pydantic"),
    ("qrcode", "qrcode"),
    ("sqlalchemy", "sqlalchemy"),
    ("websockets", "websockets"),
)


class HermesPluginContext(Protocol):
    def get_config(self, key: str) -> object: ...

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

    def register_hook(
        self,
        hook_name: str,
        callback: Callable[..., object],
    ) -> object: ...

    def register_platform_handler(
        self,
        platform: str,
        factory: Callable[[object, Any], object],
    ) -> object: ...

    def register_tool(
        self,
        *,
        name: str,
        toolset: str,
        schema: dict[str, object],
        handler: Callable[[object], object],
        **options: object,
    ) -> object: ...


@dataclasses.dataclass(frozen=True)
class HermesSurfaces:
    runtime_config: plugin_config.PluginRuntimeConfig
    platform_runtime_factory: Callable[
        [chat_domain.ChatTurnDispatcher],
        hermes_platform_adapter.PlatformAdapterRuntime,
    ]
    status_reporter_factory: Callable[[], status_cli.StatusReporter]
    pairing_controller_factory: Callable[[], pairing_cli.PairingCliController]
    qr_renderer: pairing_domain.QrCodeRenderer
    turn_hook_bridge: hermes_turn_hooks.HermesTurnHookBridge
    standalone_sender: Callable[..., Awaitable[dict[str, object]]]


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


def _try_hermes_plugin_data_dir() -> pathlib.Path | None:
    try:
        plugin_storage = importlib.import_module("plugins.plugin_storage")
    except ImportError:
        return None

    resolve_dir = getattr(plugin_storage, "plugin_data_dir", None)
    if not callable(resolve_dir):
        return None

    try:
        resolved = resolve_dir(plugin_config.PLUGIN_NAME)
    except OSError:
        return None
    return pathlib.Path(resolved) if isinstance(resolved, (str, pathlib.Path)) else None


def default_plugin_data_dir() -> pathlib.Path:
    resolved = _try_hermes_plugin_data_dir()
    if resolved is not None:
        return resolved
    return plugin_config.plugin_data_dir_under(default_hermes_home())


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


def register_hermes_surfaces(
    ctx: HermesPluginContext,
    surfaces: HermesSurfaces,
) -> None:
    def _validate_config(platform_config: object) -> bool:
        override = hermes_platform_adapter.extract_relay_url_override(platform_config)
        return surfaces.runtime_config.relay_for(override) is not None

    def _env_enablement() -> dict[str, object] | None:
        if surfaces.runtime_config.relay_url is None:
            return None
        return {
            "relay_url": surfaces.runtime_config.relay_url,
            "home_channel": {"chat_id": inbox_domain.INBOX_CHAT_ID, "name": "Inbox"},
        }

    ctx.register_platform(
        name=plugin_config.PLUGIN_NAME,
        label="Apollo",
        adapter_factory=lambda cfg: (
            hermes_platform_adapter.create_apollo_platform_adapter(
                cfg,
                surfaces.platform_runtime_factory,
            )
        ),
        check_fn=check_platform_dependencies,
        validate_config=_validate_config,
        is_connected=_validate_config,
        required_env=[plugin_config.APOLLO_RELAY_URL_ENV],
        install_hint=_platform_install_hint(),
        env_enablement_fn=_env_enablement,
        cron_deliver_env_var="APOLLO_HOME_CHANNEL",
        standalone_sender_fn=surfaces.standalone_sender,
        emoji="🚀",
        platform_hint=hermes_platform_hint.PLATFORM_HINT,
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

    _register_turn_hooks(ctx, surfaces.turn_hook_bridge)
    _register_screen_tool(ctx)
    _register_phone_tools(ctx)
    _register_screen_notes(ctx)
    _register_call_notes(ctx)


def _register_turn_hooks(
    ctx: HermesPluginContext, bridge: hermes_turn_hooks.HermesTurnHookBridge
) -> None:
    # A plugin reload calls register() again but keeps the connected adapter, so the
    # new hooks must follow that adapter's bridge.
    live = hermes_turn_hooks.LiveTurnHooks(bridge)
    ctx.register_platform_handler(plugin_config.PLUGIN_NAME, live.attach)
    handlers = hermes_turn_hooks.HermesTurnHookBridge
    ctx.register_hook(HOOK_ON_STREAM_DELTA, live.forward(handlers.handle_stream_delta))
    ctx.register_hook(HOOK_ON_STREAM_END, live.forward(handlers.handle_stream_end))
    ctx.register_hook(
        HOOK_API_REQUEST_ERROR, live.forward(handlers.handle_api_request_error)
    )
    ctx.register_hook(
        HOOK_PRE_API_REQUEST, live.forward(handlers.handle_pre_api_request)
    )
    ctx.register_hook(
        HOOK_POST_API_REQUEST, live.forward(handlers.handle_post_api_request)
    )
    ctx.register_hook(
        HOOK_ON_INTERIM_MESSAGE, live.forward(handlers.handle_interim_message)
    )
    ctx.register_hook(HOOK_ON_TOOL_START, live.forward(handlers.handle_tool_start))
    ctx.register_hook(HOOK_POST_TOOL_CALL, live.forward(handlers.handle_post_tool_call))


def _register_screen_tool(ctx: HermesPluginContext) -> None:
    tool = screen_tool.LookAtScreenTool(screen_tool.hermes_runtime())
    ctx.register_platform_handler(plugin_config.PLUGIN_NAME, tool.attach)
    ctx.register_tool(
        name=tool_result.TOOL_NAME,
        toolset=hermes_tool.TOOLSET,
        schema=screen_tool.SCHEMA,
        handler=tool.handle,
        emoji="📱",
        default_platforms=(plugin_config.PLUGIN_NAME,),
    )


def _register_phone_tools(ctx: HermesPluginContext) -> None:
    turn = hermes_tool.hermes_turn(hermes_turn_hooks.read_hermes_session_env)
    tools = phone_tool.PhoneControlTools(turn)
    ctx.register_platform_handler(plugin_config.PLUGIN_NAME, tools.attach)
    for definition in phone_tool.DEFINITIONS:
        # Hermes freezes a running chat's tool list, so a check_fn that waits for a
        # phone to offer control would hide these from the chat that needs them.
        ctx.register_tool(
            name=definition.name,
            toolset=hermes_tool.TOOLSET,
            schema=definition.schema,
            handler=functools.partial(tools.handle, definition.arguments),
            emoji="📱",
            default_platforms=(plugin_config.PLUGIN_NAME,),
        )


def _register_screen_notes(ctx: HermesPluginContext) -> None:
    screen_notes = hermes_notes.ScreenNotes(hermes_turn_hooks.read_hermes_session_env)
    ctx.register_platform_handler(plugin_config.PLUGIN_NAME, screen_notes.attach)
    ctx.register_hook(HOOK_PRE_LLM_CALL, screen_notes.handle_pre_llm_call)


def _register_call_notes(ctx: HermesPluginContext) -> None:
    call_notes = live_notes.HermesCallNotes(hermes_turn_hooks.read_hermes_session_env)
    ctx.register_platform_handler(plugin_config.PLUGIN_NAME, call_notes.attach)
    ctx.register_hook(HOOK_PRE_LLM_CALL, call_notes.handle_pre_llm_call)


class HermesLifecycleAdapter:
    def __init__(self, ctx: HermesPluginContext) -> None:
        self._ctx = ctx

    def register_unload_handler(self, callback: Callable[[], None]) -> None:
        self._ctx.on_unload(callback)
