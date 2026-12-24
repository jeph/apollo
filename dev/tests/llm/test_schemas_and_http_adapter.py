from __future__ import annotations

import json
import re

import httpx
import pytest

from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.llm import domain, http_adapter, schemas
from apollo_dev.stack import domain as stack_domain


class TestLlmSchemas:
    def test_should_parse_batch_payload_with_tool_calls_and_errors(self) -> None:
        raw = json.dumps(
            {
                "replies": [
                    {
                        "content": "Checking weather",
                        "reasoning_content": "Need city",
                        "tool_calls": [
                            {
                                "id": "call_1",
                                "name": "weather",
                                "arguments": {"city": "Paris", "unit": "c"},
                            },
                        ],
                        "chunk_size": 4,
                    },
                    {
                        "status_code": 503,
                        "error_message": "Upstream overloaded",
                    },
                ],
            },
        )
        expected = (
            domain.ScriptedReply(
                content="Checking weather",
                reasoning_content="Need city",
                tool_calls=(
                    domain.ToolCall(
                        id="call_1",
                        name="weather",
                        arguments='{"city": "Paris", "unit": "c"}',
                    ),
                ),
                finish_reason="tool_calls",
                status_code=200,
                error_message="",
                chunk_size=4,
            ),
            domain.ScriptedReply(
                content="",
                reasoning_content="",
                tool_calls=(),
                finish_reason="stop",
                status_code=503,
                error_message="Upstream overloaded",
                chunk_size=0,
            ),
        )

        actual = schemas.parse_queue_payload_json(raw)

        assert actual == expected

    @pytest.mark.parametrize(
        "bad_payload",
        [
            '{"replies": []}',
            '{"replies": [{"message": "wrong field name"}]}',
            '{"replies": [{}]}',
            '{"replies": [{"content": 123}]}',
            '{"replies": [{"content": "ok", "status_code": true}]}',
            '{"replies": [{"content": "ok", "error_message": "boom"}]}',
            '{"replies": [{"content": "ok", "status_code": 500}]}',
            '{"replies": [{"content": "ok", "chunk_size": -1}]}',
            (
                '{"replies": [{"tool_calls": '
                '[{"id": "1", "name": "f", "arguments": "{bad"}]}]}'
            ),
            '{"replies": [{"content": "ok"}], "unexpected": 1}',
        ],
    )
    def test_should_reject_invalid_queue_payload_schemas(
        self,
        bad_payload: str,
    ) -> None:
        with pytest.raises(fakes_domain.SchemaError):
            schemas.parse_queue_payload_json(bad_payload)


class TestHttpFakeLlmClient:
    def test_should_call_control_endpoints_and_map_responses(self) -> None:
        seen_requests: list[tuple[str, str, object]] = []

        def handler(request: httpx.Request) -> httpx.Response:
            body: object = json.loads(request.content) if request.content else None
            seen_requests.append((request.method, request.url.path, body))
            routes: dict[tuple[str, str], dict[str, object]] = {
                ("GET", "/health"): {"status": "ok", "model": "fake-gpt"},
                ("GET", "/v1/models"): {
                    "object": "list",
                    "data": [
                        {
                            "id": "fake-gpt",
                            "object": "model",
                            "owned_by": "apollo-fake-llm",
                        },
                    ],
                },
                ("POST", "/_control/queue"): {"queued": 1},
                ("GET", "/_control/requests"): {
                    "requests": [
                        {
                            "model": "fake-gpt",
                            "stream": True,
                            "messages": [{"role": "user", "content": "Ping"}],
                        },
                    ],
                },
                ("POST", "/_control/reset"): {"status": "reset"},
            }
            return httpx.Response(200, json=routes[(request.method, request.url.path)])

        reply = domain.ScriptedReply(content="Pong", reasoning_content="Think")
        with httpx.Client(transport=httpx.MockTransport(handler)) as http_client:
            adapter = http_adapter.HttpFakeLlmClient(
                "http://127.0.0.1:8000",
                http_client,
            )
            controller = domain.LlmController(adapter)
            assert controller.health() == domain.LlmHealth(
                status="ok",
                model="fake-gpt",
            )
            assert controller.models() == (
                domain.ModelInfo(
                    id="fake-gpt",
                    object="model",
                    owned_by="apollo-fake-llm",
                ),
            )
            assert controller.queue_replies((reply,)) == domain.QueueResult(queued=1)
            assert controller.recorded_requests() == (
                domain.RecordedRequest(
                    model="fake-gpt",
                    stream=True,
                    messages=(domain.RecordedMessage(role="user", content="Ping"),),
                ),
            )
            assert controller.reset() == domain.ResetResult(status="reset")

        assert seen_requests == [
            ("GET", "/health", None),
            ("GET", "/v1/models", None),
            (
                "POST",
                "/_control/queue",
                {
                    "replies": [
                        {
                            "content": "Pong",
                            "reasoning_content": "Think",
                            "finish_reason": "stop",
                            "status_code": 200,
                            "error_message": "",
                            "chunk_size": 0,
                            "chunk_delay_ms": 0,
                        },
                    ],
                },
            ),
            ("GET", "/_control/requests", None),
            ("POST", "/_control/reset", None),
        ]

    def test_should_reject_invalid_response_schema_from_server(self) -> None:
        def handler(_: httpx.Request) -> httpx.Response:
            return httpx.Response(200, json={"status": "broken", "model": "fake-gpt"})

        with httpx.Client(transport=httpx.MockTransport(handler)) as http_client:
            adapter = http_adapter.HttpFakeLlmClient(
                "http://127.0.0.1:8000",
                http_client,
            )
            with pytest.raises(fakes_domain.SchemaError):
                adapter.health()

    def test_should_show_why_the_server_rejected_a_request(self) -> None:
        def handler(_: httpx.Request) -> httpx.Response:
            return httpx.Response(
                400,
                json={"error": {"message": "Field 'replies' must be a list."}},
            )

        with httpx.Client(transport=httpx.MockTransport(handler)) as http_client:
            adapter = http_adapter.HttpFakeLlmClient(
                "http://127.0.0.1:8000",
                http_client,
            )
            with pytest.raises(
                fakes_domain.SchemaError,
                match=re.escape("Field 'replies' must be a list."),
            ):
                adapter.reset()

    def test_should_adapt_llm_health_errors_for_stack_health_checker(self) -> None:
        def handler(_: httpx.Request) -> httpx.Response:
            return httpx.Response(503, text="down")

        with httpx.Client(transport=httpx.MockTransport(handler)) as http_client:
            checker = http_adapter.HttpStackLlmHealthChecker(http_client)
            with pytest.raises(stack_domain.HealthCheckError):
                checker.check_health("http://127.0.0.1:8000")
