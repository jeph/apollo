from __future__ import annotations

from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from collections.abc import Callable


class HermesPluginContext(Protocol):
    def on_unload(self, callback: Callable[[], None]) -> object: ...


class HermesLifecycleAdapter:
    def __init__(self, ctx: HermesPluginContext) -> None:
        self._ctx = ctx

    def register_unload_handler(self, callback: Callable[[], None]) -> None:
        self._ctx.on_unload(callback)
