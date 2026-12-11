from __future__ import annotations

from typing import TYPE_CHECKING

import apollo_plugin
from apollo_plugin.lifecycle import domain

if TYPE_CHECKING:
    from collections.abc import Callable


class FakeLifecycleRegistrar:
    def __init__(self) -> None:
        self.unload_handlers: list[Callable[[], None]] = []

    def register_unload_handler(self, callback: Callable[[], None]) -> None:
        self.unload_handlers.append(callback)


class FakeHermesContext:
    def __init__(self) -> None:
        self.unload_callbacks: list[Callable[[], None]] = []

    def on_unload(self, callback: Callable[[], None]) -> object:
        self.unload_callbacks.append(callback)
        return callback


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
    def test_should_register_apollo_plugin_with_hermes_context(self) -> None:
        ctx = FakeHermesContext()
        expected = domain.RegistrationStatus(
            plugin_name="apollo",
            version="0.1.0",
            active=True,
        )

        actual = apollo_plugin.register(ctx)

        assert actual == expected
        assert len(ctx.unload_callbacks) == 1
