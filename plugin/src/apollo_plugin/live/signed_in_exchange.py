from __future__ import annotations

import importlib
import logging
from typing import TYPE_CHECKING, Any

from apollo_plugin.live import chatgpt_exchange, domain

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping

_PROVIDER = "openai-codex"
_ORIGIN = "https://chatgpt.com"
_RATE_LIMITED_CODE = "codex_rate_limited"

_HERMES_ERRORS = (RuntimeError, OSError, ValueError, LookupError, TypeError)

_LOGGER = logging.getLogger(__name__)


class SignedInExchange:
    def __init__(
        self,
        request_signed_in: Callable[..., Any],
        *,
        headers: Mapping[str, str],
        now_ms: Callable[[], int],
    ) -> None:
        self._request_signed_in = request_signed_in
        self._headers = headers
        self._now_ms = now_ms

    def post(
        self, route: chatgpt_exchange.Route, request: Mapping[str, object]
    ) -> chatgpt_exchange.Reply:
        httpx: Any = importlib.import_module("httpx")
        try:
            response: Any = self._request_signed_in(
                _PROVIDER,
                "POST",
                f"{_ORIGIN}{route.path}",
                json=request,
                headers={**self._headers, **route.headers},
                timeout=route.timeout_seconds,
            )
        except (*_HERMES_ERRORS, httpx.HTTPError) as error:
            _LOGGER.warning("Live sign-in request failed (%s)", type(error).__name__)
            raise self._live_error(error) from None
        return chatgpt_exchange.Reply(
            status=response.status,
            location=response.headers.get("location"),
            body=response.body,
        )

    def is_signed_in(self) -> bool | None:
        try:
            auth: Any = importlib.import_module("hermes_cli.auth_codex")
            # Unlike `get_codex_auth_status`, this never writes to the stored sign-in.
            auth.resolve_codex_runtime_credentials(read_only=True)
        except (*_HERMES_ERRORS, ImportError, AttributeError) as error:
            if getattr(error, "relogin_required", False):
                return False
            if getattr(error, "code", None) == _RATE_LIMITED_CODE:
                return True
            _LOGGER.warning("Live sign-in check failed (%s)", type(error).__name__)
            return None
        return True

    def _live_error(self, error: Exception) -> domain.LiveError:
        requests: Any = importlib.import_module("hermes_cli.plugin_provider_requests")
        if isinstance(error, requests.ProviderNotSignedIn):
            return domain.NotSignedInError()
        if getattr(error, "code", None) != _RATE_LIMITED_CODE:
            return domain.UnavailableError()
        wait_seconds = getattr(error, "retry_after", None)
        if wait_seconds is None:
            # Hermes gives the same code when only renewing the sign-in is limited.
            return domain.RefusedError(chatgpt_exchange.BUSY_MESSAGE)
        return chatgpt_exchange.used_up(self._now_ms() + int(wait_seconds * 1000))
