from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.fakes import http_adapter as fakes_http_adapter
from apollo_dev.stack import domain as stack_domain
from apollo_dev.voice import domain, schemas

if TYPE_CHECKING:
    from collections.abc import Mapping

    import httpx


class HttpFakeVoiceClient:
    def __init__(self, base_url: str, client: httpx.Client) -> None:
        self._http = fakes_http_adapter.FakeServiceHttp("fake-voice", base_url, client)

    def health(self) -> domain.VoiceHealth:
        response = self._http.request("GET", "/health")
        return schemas.parse_health_response(response.text)

    def queue_scripts(
        self,
        scripts: tuple[Mapping[str, object], ...],
    ) -> domain.QueueResult:
        payload = {"scripts": list(scripts)}
        response = self._http.request("POST", "/_control/queue", payload)
        return schemas.parse_queue_response(response.text)

    def queue_look(self, look: domain.Look) -> domain.QueueResult:
        scripted = {
            "for": look.kind,
            "text": look.text,
            "orders": look.orders,
            "told": look.is_told,
            "delay": look.delay_seconds,
            "refuse": None if look.refuse_as is None else {"as": look.refuse_as},
        }
        payload = {"looks": [scripted]}
        response = self._http.request("POST", "/_control/looks", payload)
        return schemas.parse_queue_response(response.text)

    def looks(self) -> tuple[domain.AskedLook, ...]:
        response = self._http.request("GET", "/_control/looks")
        return schemas.parse_looks_response(response.text)

    def set_allowance(self, allowance: domain.Allowance) -> domain.Allowance:
        payload = {
            "used_percent": allowance.used_percent,
            "resets_at": allowance.resets_at,
        }
        response = self._http.request("POST", "/_control/usage", payload)
        return schemas.parse_usage_response(response.text)

    def reset(self) -> domain.ResetResult:
        response = self._http.request("POST", "/_control/reset")
        return schemas.parse_reset_response(response.text)

    def cue(self) -> domain.CueResult:
        response = self._http.request("POST", "/_control/cue")
        return schemas.parse_cue_response(response.text)

    def calls(self) -> tuple[domain.VoiceCall, ...]:
        response = self._http.request("GET", "/_control/calls")
        return schemas.parse_calls_response(response.text)

    def audio(self, call_id: str) -> bytes:
        return self._http.request("GET", f"/_control/calls/{call_id}/audio").content


class HttpStackVoiceHealthChecker:
    def __init__(self, client: httpx.Client) -> None:
        self._client = client

    def check_health(self, fake_voice_url: str) -> stack_domain.VoiceHealthSummary:
        try:
            health = HttpFakeVoiceClient(fake_voice_url, self._client).health()
        except (fakes_domain.TransportError, fakes_domain.SchemaError) as error:
            raise stack_domain.HealthCheckError(str(error)) from error
        return stack_domain.VoiceHealthSummary(status=health.status)
