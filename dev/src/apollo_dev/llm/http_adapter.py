from __future__ import annotations

import json

import httpx

from apollo_dev.llm import domain, schemas
from apollo_dev.stack import domain as stack_domain

_HTTP_OK = 200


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


class HttpFakeLlmClient:
    def __init__(self, base_url: str, client: httpx.Client) -> None:
        self._base_url = base_url.rstrip("/")
        self._client = client

    def health(self) -> domain.LlmHealth:
        body = self._request("GET", "/health")
        return schemas.parse_health_response(body)

    def models(self) -> tuple[domain.ModelInfo, ...]:
        body = self._request("GET", "/v1/models")
        return schemas.parse_models_response(body)

    def queue_replies(
        self,
        replies: tuple[domain.ScriptedReply, ...],
    ) -> domain.QueueResult:
        payload = schemas.serialize_queue_payload(replies)
        body = self._request("POST", "/_control/queue", payload=payload)
        return schemas.parse_queue_response(body)

    def recorded_requests(self) -> tuple[domain.RecordedRequest, ...]:
        body = self._request("GET", "/_control/requests")
        return schemas.parse_requests_response(body)

    def reset(self) -> domain.ResetResult:
        body = self._request("POST", "/_control/reset")
        return schemas.parse_reset_response(body)

    def _request(
        self,
        method: str,
        path: str,
        payload: dict[str, object] | None = None,
    ) -> str:
        url = f"{self._base_url}{path}"
        try:
            response = self._client.request(method, url, json=payload)
        except httpx.HTTPError as error:
            msg = f"Failed to reach fake-llm at {url}: {error}"
            raise domain.TransportError(msg) from error

        if response.status_code != _HTTP_OK:
            detail = _extract_error_detail(response.text)
            msg = (
                f"fake-llm {method} {path} returned HTTP "
                f"{response.status_code}: {detail}"
            )
            raise domain.TransportError(msg)
        return response.text


class HttpStackLlmHealthChecker:
    def __init__(self, client: httpx.Client) -> None:
        self._client = client

    def check_health(self, fake_llm_url: str) -> stack_domain.LlmHealthSummary:
        llm_client = HttpFakeLlmClient(fake_llm_url, self._client)
        try:
            health = llm_client.health()
        except (domain.TransportError, domain.SchemaError) as error:
            msg = str(error)
            raise stack_domain.HealthCheckError(msg) from error
        return stack_domain.LlmHealthSummary(status=health.status, model=health.model)
