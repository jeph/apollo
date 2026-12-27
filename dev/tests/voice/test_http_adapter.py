from __future__ import annotations

import json

import httpx
import pytest

from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.stack import domain as stack_domain
from apollo_dev.voice import domain, http_adapter

CALL = {
    "id": "rtc_1",
    "state": "ended",
    "ended_by": None,
    "headers": {"openai-alpha": None},
    "session": {"audio": {"output": {"voice": "juniper"}}},
    "audio": {"seconds": 2, "speech_seconds": 1.5, "loudest_level": 0.25},
    "received": [{"at": 1, "message": {"type": "session.close"}}],
    "sent": [],
}
CHECK = {
    "model": "gpt-6-luna",
    "asked": "At 8:15.",
    "headers": {"authorization": True},
}
ANSWERS: dict[tuple[str, str], dict[str, object]] = {
    ("GET", "/health"): {"status": "ok"},
    ("POST", "/_control/queue"): {"queued": 2},
    ("POST", "/_control/checks"): {"queued": 1},
    ("GET", "/_control/checks"): {"checks": [CHECK]},
    ("POST", "/_control/usage"): {
        "used_percent": 100,
        "resets_at": 4_000_000_000,
    },
    ("POST", "/_control/reset"): {"status": "reset"},
    ("POST", "/_control/cue"): {"call_id": "rtc_1"},
    ("GET", "/_control/calls"): {"calls": [CALL]},
}


class TestHttpFakeVoiceClient:
    def test_should_call_control_endpoints_and_map_responses(self) -> None:
        sent: list[tuple[str, object]] = []

        def handler(request: httpx.Request) -> httpx.Response:
            if request.content:
                sent.append((request.url.path, json.loads(request.content)))
            if request.url.path == "/_control/calls/rtc_1/audio":
                return httpx.Response(200, content=b"RIFF")
            answer = ANSWERS[(request.method, request.url.path)]
            return httpx.Response(200, json=answer)

        allowance = domain.Allowance(100, 4_000_000_000)
        with httpx.Client(transport=httpx.MockTransport(handler)) as http_client:
            client = http_adapter.HttpFakeVoiceClient("http://fake:1/", http_client)

            assert client.health() == domain.VoiceHealth(status="ok")
            assert client.queue_scripts(({"hears": ["Hi"]},)) == domain.QueueResult(2)
            assert client.queue_check(
                domain.Check(is_told=True, delay_seconds=2.5, refuse_as="used_up")
            ) == domain.QueueResult(1)
            assert client.checks() == (
                domain.AskedCheck(
                    model="gpt-6-luna",
                    asked="At 8:15.",
                    headers={"authorization": True},
                ),
            )
            assert client.set_allowance(allowance) == allowance
            assert client.reset() == domain.ResetResult(status="reset")
            assert client.cue() == domain.CueResult(call_id="rtc_1")
            assert client.audio("rtc_1") == b"RIFF"
            assert client.calls() == (
                domain.VoiceCall(
                    id="rtc_1",
                    state="ended",
                    ended_by=None,
                    headers={"openai-alpha": None},
                    session={"audio": {"output": {"voice": "juniper"}}},
                    audio=domain.ReceivedAudio(2, 1.5, 0.25),
                    received=(domain.LoggedMessage(1, {"type": "session.close"}),),
                    sent=(),
                ),
            )

        assert sent == [
            ("/_control/queue", {"scripts": [{"hears": ["Hi"]}]}),
            (
                "/_control/checks",
                {"checks": [{"told": True, "delay": 2.5, "refuse": {"as": "used_up"}}]},
            ),
            ("/_control/usage", {"used_percent": 100, "resets_at": 4_000_000_000}),
        ]

    def test_should_show_why_a_script_was_rejected(self) -> None:
        answer = httpx.Response(400, json={"error": {"message": "Unknown field"}})
        transport = httpx.MockTransport(lambda _: answer)
        with httpx.Client(transport=transport) as http_client:
            client = http_adapter.HttpFakeVoiceClient("http://fake:1", http_client)

            with pytest.raises(fakes_domain.SchemaError, match="Unknown field"):
                client.queue_scripts(({"stepz": []},))

    def test_should_report_a_broken_fake_to_the_stack_health_check(self) -> None:
        transport = httpx.MockTransport(lambda _: httpx.Response(503, text="down"))
        with httpx.Client(transport=transport) as http_client:
            checker = http_adapter.HttpStackVoiceHealthChecker(http_client)

            with pytest.raises(stack_domain.HealthCheckError, match="down"):
                checker.check_health("http://fake:1")
