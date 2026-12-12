from __future__ import annotations

import httpx
import pydantic

from apollo_dev.stack import domain

_HTTP_OK = 200


class _RelayHealthDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")

    status: pydantic.StrictStr
    service: pydantic.StrictStr


class HttpRelayHealthChecker:
    def __init__(self, client: httpx.Client) -> None:
        self._client = client

    def check_health(self, relay_http_url: str) -> domain.RelayHealth:
        url = f"{relay_http_url.rstrip('/')}/health"
        try:
            response = self._client.get(url)
        except httpx.HTTPError as error:
            msg = f"Failed to reach relay health endpoint at {url}: {error}"
            raise domain.HealthCheckError(msg) from error

        if response.status_code != _HTTP_OK:
            msg = (
                f"Relay health check at {url} returned HTTP {response.status_code}: "
                f"{response.text.strip()}"
            )
            raise domain.HealthCheckError(msg)

        try:
            dto = _RelayHealthDto.model_validate_json(response.text)
        except pydantic.ValidationError as error:
            msg = f"Relay health response at {url} failed schema validation: {error}"
            raise domain.HealthCheckError(msg) from error

        return domain.RelayHealth(status=dto.status, service=dto.service)
