from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.fakes import http_adapter as fakes_http_adapter
from apollo_dev.skydive import domain, schemas
from apollo_dev.voice import schemas as voice_schemas

if TYPE_CHECKING:
    from collections.abc import Mapping

    import httpx

    from apollo_dev.voice import domain as voice_domain

_CONTROL = "/_control/skydive"


class HttpFakeSkydiveClient:
    def __init__(self, base_url: str, client: httpx.Client) -> None:
        self._http = fakes_http_adapter.FakeServiceHttp("fake-voice", base_url, client)

    def queue_scripts(
        self,
        scripts: tuple[Mapping[str, object], ...],
    ) -> voice_domain.QueueResult:
        payload = {"scripts": list(scripts)}
        response = self._http.request("POST", f"{_CONTROL}/queue", payload)
        return voice_schemas.parse_queue_response(response.text)

    def cue(self) -> domain.CueResult:
        response = self._http.request("POST", f"{_CONTROL}/cue")
        return schemas.parse_cue_response(response.text)

    def reset(self) -> voice_domain.ResetResult:
        response = self._http.request("POST", "/_control/reset")
        return voice_schemas.parse_reset_response(response.text)

    def sessions(self) -> tuple[domain.Session, ...]:
        response = self._http.request("GET", f"{_CONTROL}/sessions")
        return schemas.parse_sessions_response(response.text)

    def first_picture(self, session_id: str) -> bytes:
        return self._picture(session_id, "first")

    def latest_picture(self, session_id: str) -> bytes:
        return self._picture(session_id, "latest")

    def _picture(self, session_id: str, which: str) -> bytes:
        path = f"{_CONTROL}/sessions/{session_id}/pictures/{which}.png"
        return self._http.request("GET", path).content
