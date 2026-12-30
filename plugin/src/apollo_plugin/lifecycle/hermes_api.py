from __future__ import annotations

import dataclasses
import importlib
import operator
from typing import TYPE_CHECKING, Any, cast

from packaging import version

from apollo_plugin.chat import hermes_persistence
from apollo_plugin.commands import hermes_adapter as commands

if TYPE_CHECKING:
    import contextlib
    import pathlib
    from collections.abc import Callable
    from types import ModuleType

MINIMUM_VERSION = version.Version("1.0.1")


class UnsupportedHermesError(RuntimeError):
    def __init__(self, reason: str) -> None:
        super().__init__(
            f"Apollo requires Hermes {MINIMUM_VERSION} or later. {reason}. "
            "Update Hermes and restart the gateway."
        )


@dataclasses.dataclass(frozen=True)
class HermesApi:
    version: str
    persistence: hermes_persistence.Persistence
    commands: commands.HermesCommandSymbols
    detached_fork_origin: Callable[[], str]


def _module(name: str) -> ModuleType:
    try:
        return importlib.import_module(name)
    except ImportError as exc:
        reason = f"Cannot import {name}: {exc}"
        raise UnsupportedHermesError(reason) from exc


def _method(module: ModuleType, name: str) -> Callable[..., Any]:
    try:
        target = operator.attrgetter(name)(module)
    except AttributeError as exc:
        reason = f"Missing {module.__name__}.{name}"
        raise UnsupportedHermesError(reason) from exc
    if not callable(target):
        reason = f"Invalid {module.__name__}.{name}"
        raise UnsupportedHermesError(reason)
    return target


def _supported_version() -> str:
    identity = _method(_module("hermes_cli.version_info"), "get_version_info")()
    installed = getattr(identity, "base_version", None)
    try:
        current = version.Version(str(installed))
    except version.InvalidVersion as exc:
        reason = "Cannot determine the Hermes release"
        raise UnsupportedHermesError(reason) from exc
    if current < MINIMUM_VERSION:
        reason = f"Found Hermes {current}"
        raise UnsupportedHermesError(reason)
    return str(current)


def _load_persistence() -> hermes_persistence.Persistence:
    assembly = _module("persistence_assembly")
    open_reader = _method(assembly, "open_persistence_reader")
    open_writer = _method(assembly, "open_persistence")
    scope = _method(assembly, "profile_scope")
    sessions = _module("persistence.conversation.sessions")
    for method in (
        "list_sessions",
        "list_gateway_sessions",
        "get",
        "set_title",
        "delete_many",
    ):
        _method(sessions, f"SessionRepository.{method}")
    _method(_module("persistence.authority.admissions"), "AdmissionRepository.list")
    for record in (sessions.SessionRecencyEntry, sessions.SessionListEntry):
        if not any(item.name == "session" for item in dataclasses.fields(record)):
            reason = f"Missing {record.__name__}.session"
            raise UnsupportedHermesError(reason)

    def require_database(home: pathlib.Path) -> None:
        path = home / "state.db"
        if not path.is_file():
            raise FileNotFoundError(path)

    def reader(
        home: pathlib.Path,
    ) -> contextlib.AbstractContextManager[hermes_persistence.PersistenceHandle]:
        require_database(home)
        return cast(
            "contextlib.AbstractContextManager[hermes_persistence.PersistenceHandle]",
            open_reader(home),
        )

    def writer(
        home: pathlib.Path,
    ) -> contextlib.AbstractContextManager[hermes_persistence.PersistenceHandle]:
        require_database(home)
        return cast(
            "contextlib.AbstractContextManager[hermes_persistence.PersistenceHandle]",
            open_writer(scope(home=home)),
        )

    return hermes_persistence.Persistence(
        reader=reader,
        writer=writer,
        session_query=_method(sessions, "SessionQuery"),
        session_window=_method(sessions, "SessionWindow"),
        media_root=_method(
            _module("gateway.session_ingress_media"), "native_inputs_root"
        ),
    )


def load() -> HermesApi:
    installed = _supported_version()
    registry = _module("hermes_cli.commands")
    _method(registry, "CommandDef.describe")
    try:
        return HermesApi(
            version=installed,
            persistence=_load_persistence(),
            commands=commands.HermesCommandSymbols(
                command_registry=registry.COMMAND_REGISTRY,
                is_gateway_available=_method(registry, "_is_gateway_available"),
                resolve_config_gates=_method(registry, "_resolve_config_gates"),
                iter_plugin_command_entries=_method(
                    registry, "_iter_plugin_command_entries"
                ),
            ),
            detached_fork_origin=_method(
                _module("agent.turn_facade"), "detached_fork_origin"
            ),
        )
    except (AttributeError, TypeError) as exc:
        reason = f"Incompatible Hermes API: {exc}"
        raise UnsupportedHermesError(reason) from exc
