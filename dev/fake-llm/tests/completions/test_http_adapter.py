from __future__ import annotations

import contextlib
import http.client
import io
import json
import threading
from typing import TYPE_CHECKING

from apollo_fake_llm.completions import domain, http_adapter

if TYPE_CHECKING:
    from collections.abc import Generator


class FixedClock:
    def __init__(self, timestamp: int) -> None:
        self._timestamp = timestamp

    def now_unix_seconds(self) -> int:
        return self._timestamp


class FixedIdGenerator:
    def __init__(self) -> None:
        self._counter = 0

    def next_completion_id(self) -> str:
        self._counter += 1
        return f"chatcmpl-test-{self._counter}"


@contextlib.contextmanager
def running_server(model_id: str = "fake-gpt") -> Generator[tuple[str, int]]:
    engine = domain.CompletionEngine(
        clock=FixedClock(1_700_000_100),
        id_generator=FixedIdGenerator(),
    )
    app = http_adapter.FakeLlmApplication(engine=engine, model_id=model_id)
    server = http_adapter.create_server("127.0.0.1", 0, app)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    host = str(server.server_address[0])
    port = int(server.server_address[1])
    try:
        yield host, port
    finally:
        server.shutdown()
        server.server_close()
        thread.join(timeout=2)


def http_json(
    address: tuple[str, int],
    path: str,
    method: str = "GET",
    payload: dict[str, object] | None = None,
) -> tuple[int, dict[str, object]]:
    body = None if payload is None else json.dumps(payload).encode("utf-8")
    headers = {} if body is None else {"Content-Type": "application/json"}
    connection = http.client.HTTPConnection(address[0], address[1], timeout=5)
    try:
        connection.request(method, path, body=body, headers=headers)
        response = connection.getresponse()
        parsed: object = json.loads(response.read().decode("utf-8"))
        assert isinstance(parsed, dict)
        return response.status, {str(key): value for key, value in parsed.items()}
    finally:
        connection.close()


def http_text(
    address: tuple[str, int],
    path: str,
    payload: dict[str, object],
) -> tuple[int, str]:
    body = json.dumps(payload).encode("utf-8")
    connection = http.client.HTTPConnection(address[0], address[1], timeout=5)
    try:
        connection.request(
            "POST",
            path,
            body=body,
            headers={"Content-Type": "application/json"},
        )
        response = connection.getresponse()
        return response.status, response.read().decode("utf-8")
    finally:
        connection.close()


class TestFakeLlmHttpAdapter:
    def test_should_reject_wrong_methods_before_reading_a_body(self) -> None:
        with running_server() as address:
            result = http_json(address, "/v1/chat/completions")

        assert result == (405, {"error": {"message": "Method not allowed."}})

    def test_should_report_unknown_paths_even_with_an_unsupported_method(self) -> None:
        with running_server() as address:
            result = http_json(address, "/missing", method="DELETE")

        assert result == (404, {"error": {"message": "Unknown route: /missing"}})

    def test_should_serve_health_and_models_endpoints(self) -> None:
        with running_server(model_id="apollo-test-model") as address:
            health_status, health_body = http_json(address, "/health")
            models_status, models_body = http_json(address, "/v1/models")

        assert health_status == 200
        assert health_body == {"status": "ok", "model": "apollo-test-model"}
        assert models_status == 200
        assert models_body == {
            "object": "list",
            "data": [
                {
                    "id": "apollo-test-model",
                    "object": "model",
                    "owned_by": "apollo-fake-llm",
                }
            ],
        }

    def test_should_serve_scripted_completion_and_record_requests(self) -> None:
        expected_completion = {
            "id": "chatcmpl-test-1",
            "object": "chat.completion",
            "created": 1_700_000_100,
            "model": "fake-gpt",
            "choices": [
                {
                    "index": 0,
                    "message": {
                        "role": "assistant",
                        "content": "Hello from fake LLM",
                        "reasoning_content": "Step one",
                    },
                    "finish_reason": "stop",
                }
            ],
            "usage": {
                "prompt_tokens": 1,
                "completion_tokens": 1,
                "total_tokens": 2,
            },
        }
        expected_requests = {
            "requests": [
                {
                    "model": "fake-gpt",
                    "stream": False,
                    "messages": [{"role": "user", "content": "Say hi"}],
                }
            ]
        }

        with running_server() as address:
            queue_status, queue_body = http_json(
                address,
                "/_control/queue",
                method="POST",
                payload={
                    "replies": [
                        {
                            "content": "Hello from fake LLM",
                            "reasoning_content": "Step one",
                        }
                    ]
                },
            )
            comp_status, comp_body = http_json(
                address,
                "/v1/chat/completions",
                method="POST",
                payload={
                    "model": "fake-gpt",
                    "messages": [{"role": "user", "content": "Say hi"}],
                },
            )
            req_status, req_body = http_json(address, "/_control/requests")

        assert queue_status == 200
        assert queue_body == {"queued": 1}
        assert comp_status == 200
        assert comp_body == expected_completion
        assert req_status == 200
        assert req_body == expected_requests

    def test_should_stream_sse_chunks_with_reasoning_and_content(self) -> None:
        expected_events = [
            {
                "id": "chatcmpl-test-1",
                "object": "chat.completion.chunk",
                "created": 1_700_000_100,
                "model": "fake-gpt",
                "choices": [
                    {"index": 0, "delta": {"role": "assistant"}, "finish_reason": None}
                ],
            },
            {
                "id": "chatcmpl-test-1",
                "object": "chat.completion.chunk",
                "created": 1_700_000_100,
                "model": "fake-gpt",
                "choices": [
                    {
                        "index": 0,
                        "delta": {"reasoning_content": "Pl"},
                        "finish_reason": None,
                    }
                ],
            },
            {
                "id": "chatcmpl-test-1",
                "object": "chat.completion.chunk",
                "created": 1_700_000_100,
                "model": "fake-gpt",
                "choices": [
                    {
                        "index": 0,
                        "delta": {"reasoning_content": "an"},
                        "finish_reason": None,
                    }
                ],
            },
            {
                "id": "chatcmpl-test-1",
                "object": "chat.completion.chunk",
                "created": 1_700_000_100,
                "model": "fake-gpt",
                "choices": [
                    {"index": 0, "delta": {"content": "Hi"}, "finish_reason": None}
                ],
            },
            {
                "id": "chatcmpl-test-1",
                "object": "chat.completion.chunk",
                "created": 1_700_000_100,
                "model": "fake-gpt",
                "choices": [
                    {"index": 0, "delta": {"content": "!"}, "finish_reason": None}
                ],
            },
            {
                "id": "chatcmpl-test-1",
                "object": "chat.completion.chunk",
                "created": 1_700_000_100,
                "model": "fake-gpt",
                "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}],
            },
        ]

        with running_server() as address:
            http_json(
                address,
                "/_control/queue",
                method="POST",
                payload={
                    "replies": [
                        {
                            "reasoning_content": "Plan",
                            "content": "Hi!",
                            "chunk_size": 2,
                        }
                    ]
                },
            )
            status, raw_stream = http_text(
                address,
                "/v1/chat/completions",
                payload={
                    "model": "fake-gpt",
                    "stream": True,
                    "messages": [{"role": "user", "content": "Stream"}],
                },
            )

        lines = [line for line in raw_stream.splitlines() if line.startswith("data: ")]
        assert status == 200
        assert lines[-1] == "data: [DONE]"
        actual_events = [json.loads(line.removeprefix("data: ")) for line in lines[:-1]]
        assert actual_events == expected_events

    def test_should_return_scripted_http_error_response(self) -> None:
        with running_server() as address:
            http_json(
                address,
                "/_control/queue",
                method="POST",
                payload={
                    "replies": [
                        {
                            "status_code": 503,
                            "error_message": "Upstream overloaded",
                        }
                    ]
                },
            )
            status, body = http_json(
                address,
                "/v1/chat/completions",
                method="POST",
                payload={
                    "model": "fake-gpt",
                    "messages": [{"role": "user", "content": "Fail"}],
                },
            )

        assert status == 503
        assert body == {"error": {"message": "Upstream overloaded"}}

    def test_should_sleep_between_sse_chunks_when_chunk_delay_ms_is_set(self) -> None:
        recorded_sleeps: list[float] = []
        engine = domain.CompletionEngine(
            clock=FixedClock(1_700_000_200),
            id_generator=FixedIdGenerator(),
        )
        engine.enqueue(
            (domain.ScriptedReply(content="abcd", chunk_size=2, chunk_delay_ms=75),),
        )
        app = http_adapter.FakeLlmApplication(
            engine,
            model_id="fake-gpt",
            sleep=recorded_sleeps.append,
        )
        body = json.dumps(
            {
                "model": "fake-gpt",
                "stream": True,
                "messages": [{"role": "user", "content": "Slow"}],
            },
        ).encode("utf-8")
        statuses: list[str] = []

        def _start_response(status: str, _headers: list[tuple[str, str]]) -> None:
            statuses.append(status)

        chunks = list(
            app(
                {
                    "REQUEST_METHOD": "POST",
                    "PATH_INFO": "/v1/chat/completions",
                    "CONTENT_LENGTH": str(len(body)),
                    "wsgi.input": io.BytesIO(body),
                },
                _start_response,
            ),
        )

        assert statuses == ["200 OK"]
        assert len(chunks) == 5
        assert recorded_sleeps == [0.075, 0.075, 0.075, 0.075]
