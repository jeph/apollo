from __future__ import annotations

from apollo_plugin.lifecycle import domain, hermes_adapter

PLUGIN_METADATA = domain.PluginMetadata(name="apollo", version="0.1.0")


def register(
    ctx: hermes_adapter.HermesPluginContext,
) -> domain.RegistrationStatus:
    lifecycle = domain.PluginLifecycle(PLUGIN_METADATA)
    registrar = hermes_adapter.HermesLifecycleAdapter(ctx)
    return lifecycle.activate(registrar)
