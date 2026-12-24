from __future__ import annotations

import http
import json
from typing import TYPE_CHECKING

import httpx

from apollo_dev.fakes import domain

if TYPE_CHECKING:
    from collections.abc import Mapping


def _extract_error_detail(body: str) -> str:
    try:
        parsed: object = json.loads(body)
    except json.JSONDecodeError:
        return body.strip()
    if not isinstance(parsed, dict):
        return body.strip()
    error_obj = parsed.get("error")
    if isinstance(error_obj, dict):
        message = error_obj.get("message")
        if isinstance(message, str) and message:
            return message
    return body.strip()


class FakeServiceHttp:
    def __init__(self, service: str, base_url: str, client: httpx.Client) -> None:
        self._service = service
        self._base_url = base_url.rstrip("/")
        self._client = client

    def request(
        self,
        method: str,
        path: str,
        payload: Mapping[str, object] | None = None,
    ) -> httpx.Response:
        url = f"{self._base_url}{path}"
        try:
            response = self._client.request(method, url, json=payload)
        except httpx.HTTPError as error:
            msg = f"Failed to reach {self._service} at {url}: {error}"
            raise domain.TransportError(msg) from error

        if response.status_code == http.HTTPStatus.OK:
            return response
        detail = _extract_error_detail(response.text)
        msg = (
            f"{self._service} {method} {path} returned HTTP "
            f"{response.status_code}: {detail}"
        )
        if response.status_code == http.HTTPStatus.BAD_REQUEST:
            raise domain.SchemaError(msg)
        raise domain.TransportError(msg)
