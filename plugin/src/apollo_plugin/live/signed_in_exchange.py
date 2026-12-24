from __future__ import annotations

import importlib
import logging
from typing import TYPE_CHECKING, Any

from apollo_plugin.live import chatgpt_calls, domain

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping

_PROVIDER = "openai-codex"
_CALL_URL = f"https://chatgpt.com{chatgpt_calls.CALL_PATH}"
_RATE_LIMITED_CODE = "codex_rate_limited"

_HERMES_ERRORS = (RuntimeError, OSError, ValueError, LookupError, TypeError)

_LOGGER = logging.getLogger(__name__)


class SignedInExchange:
    def __init__(
        self,
        request_signed_in: Callable[..., Any],
        *,
        hermes_version: str,
        now_ms: Callable[[], int],
    ) -> None:
        self._request_signed_in = request_signed_in
        self._headers = {
            **chatgpt_calls.CALL_HEADERS,
            "User-Agent": f"HermesAgent/{hermes_version}",
            "originator": "hermes-agent",
        }
        self._now_ms = now_ms

    def post(self, request: Mapping[str, object]) -> chatgpt_calls.Reply:
        httpx: Any = importlib.import_module("httpx")
        try:
            response: Any = self._request_signed_in(
                _PROVIDER,
                "POST",
                _CALL_URL,
                json=request,
                headers=self._headers,
                timeout=chatgpt_calls.REQUEST_TIMEOUT_SECONDS,
            )
        except (*_HERMES_ERRORS, httpx.HTTPError) as error:
            _LOGGER.warning("Live sign-in request failed (%s)", type(error).__name__)
            raise self._live_error(error) from None
        return chatgpt_calls.Reply(
            status=response.status,
            location=response.headers.get("location"),
            body=response.body,
        )

    def _live_error(self, error: Exception) -> domain.LiveError:
        requests: Any = importlib.import_module("hermes_cli.plugin_provider_requests")
        if isinstance(error, requests.ProviderNotSignedIn):
            return domain.NotSignedInError()
        if getattr(error, "code", None) != _RATE_LIMITED_CODE:
            return domain.UnavailableError()
        wait_seconds = getattr(error, "retry_after", None)
        if wait_seconds is None:
            return chatgpt_calls.used_up(None)
        return chatgpt_calls.used_up(self._now_ms() + int(wait_seconds * 1000))
