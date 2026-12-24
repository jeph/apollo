from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.fakes import http_adapter as fakes_http_adapter
from apollo_dev.llm import domain, schemas
from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    import httpx


class HttpFakeLlmClient:
    def __init__(self, base_url: str, client: httpx.Client) -> None:
        self._http = fakes_http_adapter.FakeServiceHttp("fake-llm", base_url, client)

    def health(self) -> domain.LlmHealth:
        response = self._http.request("GET", "/health")
        return schemas.parse_health_response(response.text)

    def models(self) -> tuple[domain.ModelInfo, ...]:
        response = self._http.request("GET", "/v1/models")
        return schemas.parse_models_response(response.text)

    def queue_replies(
        self,
        replies: tuple[domain.ScriptedReply, ...],
    ) -> domain.QueueResult:
        payload = schemas.serialize_queue_payload(replies)
        response = self._http.request("POST", "/_control/queue", payload)
        return schemas.parse_queue_response(response.text)

    def recorded_requests(self) -> tuple[domain.RecordedRequest, ...]:
        response = self._http.request("GET", "/_control/requests")
        return schemas.parse_requests_response(response.text)

    def reset(self) -> domain.ResetResult:
        response = self._http.request("POST", "/_control/reset")
        return schemas.parse_reset_response(response.text)


class HttpStackLlmHealthChecker:
    def __init__(self, client: httpx.Client) -> None:
        self._client = client

    def check_health(self, fake_llm_url: str) -> stack_domain.LlmHealthSummary:
        llm_client = HttpFakeLlmClient(fake_llm_url, self._client)
        try:
            health = llm_client.health()
        except (fakes_domain.TransportError, fakes_domain.SchemaError) as error:
            msg = str(error)
            raise stack_domain.HealthCheckError(msg) from error
        return stack_domain.LlmHealthSummary(status=health.status, model=health.model)
