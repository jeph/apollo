from __future__ import annotations

import importlib
from typing import TYPE_CHECKING, Any

import apollo_plugin

if TYPE_CHECKING:
    from apollo_plugin.lifecycle import domain as lifecycle_domain
    from apollo_plugin.lifecycle import hermes_adapter

__all__ = ["register"]


# Hermes attaches a sign-in only for calls from the plugin's own folder. It copies
# apollo_plugin elsewhere to install it, so this call has to stay in this file.
def _request_signed_in(*args: object, **kwargs: object) -> object:
    requests: Any = importlib.import_module("hermes_cli.plugin_provider_requests")
    return requests.credentialed_provider_request(*args, **kwargs)


def register(
    ctx: hermes_adapter.HermesPluginContext,
) -> lifecycle_domain.RegistrationStatus:
    return apollo_plugin.register(ctx, request_signed_in=_request_signed_in)
