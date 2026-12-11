from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from collections.abc import Callable


@dataclasses.dataclass(frozen=True)
class PluginMetadata:
    name: str
    version: str


@dataclasses.dataclass(frozen=True)
class RegistrationStatus:
    plugin_name: str
    version: str
    active: bool


class LifecycleRegistrar(Protocol):
    def register_unload_handler(self, callback: Callable[[], None]) -> None: ...


class PluginLifecycle:
    def __init__(self, metadata: PluginMetadata) -> None:
        self._metadata = metadata
        self._active = False

    def activate(self, registrar: LifecycleRegistrar) -> RegistrationStatus:
        registrar.register_unload_handler(self.deactivate)
        self._active = True
        return self.status()

    def deactivate(self) -> None:
        self._active = False

    def status(self) -> RegistrationStatus:
        return RegistrationStatus(
            plugin_name=self._metadata.name,
            version=self._metadata.version,
            active=self._active,
        )
