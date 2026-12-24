from __future__ import annotations

import contextlib
import http.client
import json
import logging
from typing import TYPE_CHECKING

from apollo_plugin.live import chatgpt_exchange, domain

if TYPE_CHECKING:
    from collections.abc import Mapping

    from apollo_plugin import config as plugin_config

_LOGGER = logging.getLogger(__name__)


class DevelopmentExchange:
    def __init__(
        self,
        address: plugin_config.LiveDevAddress,
        *,
        headers: Mapping[str, str],
    ) -> None:
        self._address = address
        self._headers = headers

    def is_signed_in(self) -> bool:
        return True

    def post(
        self, route: chatgpt_exchange.Route, request: Mapping[str, object]
    ) -> chatgpt_exchange.Reply:
        connection = http.client.HTTPConnection(
            self._address.host,
            self._address.port,
            timeout=route.timeout_seconds,
        )
        try:
            with contextlib.closing(connection):
                connection.request(
                    "POST",
                    route.path,
                    body=json.dumps(request).encode(),
                    headers={
                        **self._headers,
                        **route.headers,
                        "Content-Type": "application/json",
                    },
                )
                response = connection.getresponse()
                return chatgpt_exchange.Reply(
                    status=response.status,
                    location=response.getheader("Location"),
                    body=response.read(route.max_reply_bytes + 1),
                )
        except (OSError, http.client.HTTPException) as error:
            _LOGGER.warning(
                "Live development address failed (%s)", type(error).__name__
            )
            raise domain.UnavailableError from None
