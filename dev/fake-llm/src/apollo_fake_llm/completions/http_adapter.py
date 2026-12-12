from __future__ import annotations

import http
import json
import socketserver
import time
import wsgiref.simple_server
from collections.abc import Callable, Iterable, Iterator, Mapping
from typing import Any

from apollo_fake_llm.completions import domain

StartResponse = Callable[[str, list[tuple[str, str]]], object]
WsgiEnviron = Mapping[str, Any]

_HTTP_OK = 200
_HTTP_BAD_REQUEST = 400
_HTTP_NOT_FOUND = 404
_HTTP_METHOD_NOT_ALLOWED = 405


class InvalidPayloadError(ValueError):
    pass


def _status_line(code: int) -> str:
    try:
        phrase = http.HTTPStatus(code).phrase
    except ValueError:
        phrase = "Error"
    return f"{code} {phrase}"


def _extract_part_text(item: object) -> str:
    if not isinstance(item, Mapping):
        return ""
    text = item.get("text")
    return text if isinstance(text, str) else ""


def _extract_message_content(raw_content: object) -> str:
    if isinstance(raw_content, str):
        return raw_content
    if not isinstance(raw_content, list):
        return ""
    return "".join(_extract_part_text(item) for item in raw_content)


def parse_completion_request(
    payload: Mapping[str, object],
    default_model: str,
) -> domain.CompletionRequest:
    raw_model = payload.get("model")
    model = raw_model if isinstance(raw_model, str) and raw_model else default_model
    raw_messages = payload.get("messages")
    if not isinstance(raw_messages, list):
        msg = "Field 'messages' must be a list."
        raise InvalidPayloadError(msg)

    messages: list[domain.ChatMessage] = []
    for entry in raw_messages:
        if not isinstance(entry, Mapping):
            msg = "Each message entry must be an object."
            raise InvalidPayloadError(msg)
        role = entry.get("role")
        if not isinstance(role, str):
            msg = "Each message must include a string 'role'."
            raise InvalidPayloadError(msg)
        content = _extract_message_content(entry.get("content"))
        messages.append(domain.ChatMessage(role=role, content=content))

    stream = bool(payload.get("stream", False))
    return domain.CompletionRequest(
        model=model,
        messages=tuple(messages),
        stream=stream,
    )


def _parse_tool_calls(raw_tool_calls: object) -> tuple[domain.ToolCallSpec, ...]:
    if raw_tool_calls is None:
        return ()
    if not isinstance(raw_tool_calls, list):
        msg = "Field 'tool_calls' must be a list."
        raise InvalidPayloadError(msg)

    specs: list[domain.ToolCallSpec] = []
    for item in raw_tool_calls:
        if not isinstance(item, Mapping):
            msg = "Each tool call entry must be an object."
            raise InvalidPayloadError(msg)
        call_id = item.get("id")
        name = item.get("name")
        arguments = item.get("arguments", "{}")
        if not isinstance(call_id, str) or not isinstance(name, str):
            msg = "Each tool call requires string 'id' and 'name'."
            raise InvalidPayloadError(msg)
        encoded_args = (
            arguments if isinstance(arguments, str) else json.dumps(arguments)
        )
        specs.append(domain.ToolCallSpec(id=call_id, name=name, arguments=encoded_args))
    return tuple(specs)


def _parse_int_field(
    raw: Mapping[str, object],
    field_name: str,
    default: int,
) -> int:
    value = raw.get(field_name, default)
    if isinstance(value, bool) or not isinstance(value, int):
        msg = f"Field '{field_name}' must be an integer."
        raise InvalidPayloadError(msg)
    return value


def _parse_str_field(
    raw: Mapping[str, object],
    field_name: str,
    default: str,
) -> str:
    value = raw.get(field_name, default)
    if not isinstance(value, str):
        msg = f"Field '{field_name}' must be a string."
        raise InvalidPayloadError(msg)
    return value


def parse_scripted_replies(
    payload: Mapping[str, object],
) -> tuple[domain.ScriptedReply, ...]:
    raw_replies = payload.get("replies")
    if not isinstance(raw_replies, list):
        msg = "Field 'replies' must be a list."
        raise InvalidPayloadError(msg)

    replies: list[domain.ScriptedReply] = []
    for item in raw_replies:
        if not isinstance(item, Mapping):
            msg = "Each reply entry must be an object."
            raise InvalidPayloadError(msg)
        tool_calls = _parse_tool_calls(item.get("tool_calls"))
        default_finish = "tool_calls" if tool_calls else "stop"
        replies.append(
            domain.ScriptedReply(
                content=_parse_str_field(item, "content", ""),
                reasoning_content=_parse_str_field(item, "reasoning_content", ""),
                tool_calls=tool_calls,
                finish_reason=_parse_str_field(item, "finish_reason", default_finish),
                status_code=_parse_int_field(item, "status_code", _HTTP_OK),
                error_message=_parse_str_field(item, "error_message", ""),
                chunk_size=_parse_int_field(item, "chunk_size", 0),
                chunk_delay_ms=_parse_int_field(item, "chunk_delay_ms", 0),
            )
        )
    return tuple(replies)


def _format_tool_call_wire(spec: domain.ToolCallSpec) -> dict[str, object]:
    return {
        "id": spec.id,
        "type": "function",
        "function": {"name": spec.name, "arguments": spec.arguments},
    }


def format_completion_response(result: domain.CompletionResult) -> dict[str, object]:
    message: dict[str, object] = {
        "role": "assistant",
        "content": result.reply.content or None,
    }
    if result.reply.reasoning_content:
        message["reasoning_content"] = result.reply.reasoning_content
    if result.reply.tool_calls:
        message["tool_calls"] = [
            _format_tool_call_wire(spec) for spec in result.reply.tool_calls
        ]

    return {
        "id": result.completion_id,
        "object": "chat.completion",
        "created": result.created,
        "model": result.model,
        "choices": [
            {
                "index": 0,
                "message": message,
                "finish_reason": result.reply.finish_reason,
            }
        ],
        "usage": {
            "prompt_tokens": 1,
            "completion_tokens": 1,
            "total_tokens": 2,
        },
    }


def format_sse_events(result: domain.CompletionResult) -> tuple[bytes, ...]:
    events: list[bytes] = []

    def append_chunk(
        delta: Mapping[str, object],
        finish_reason: str | None = None,
    ) -> None:
        chunk = {
            "id": result.completion_id,
            "object": "chat.completion.chunk",
            "created": result.created,
            "model": result.model,
            "choices": [
                {
                    "index": 0,
                    "delta": dict(delta),
                    "finish_reason": finish_reason,
                }
            ],
        }
        encoded = json.dumps(chunk, separators=(",", ":")).encode("utf-8")
        events.append(b"data: " + encoded + b"\n\n")

    append_chunk({"role": "assistant"})

    for piece in domain.split_chunks(
        result.reply.reasoning_content,
        result.reply.chunk_size,
    ):
        append_chunk({"reasoning_content": piece})

    for piece in domain.split_chunks(result.reply.content, result.reply.chunk_size):
        append_chunk({"content": piece})

    for index, spec in enumerate(result.reply.tool_calls):
        append_chunk(
            {
                "tool_calls": [
                    {
                        "index": index,
                        "id": spec.id,
                        "type": "function",
                        "function": {
                            "name": spec.name,
                            "arguments": spec.arguments,
                        },
                    }
                ]
            }
        )

    append_chunk({}, finish_reason=result.reply.finish_reason)
    events.append(b"data: [DONE]\n\n")
    return tuple(events)


def format_recorded_requests(
    requests: tuple[domain.CompletionRequest, ...],
) -> dict[str, object]:
    return {
        "requests": [
            {
                "model": req.model,
                "stream": req.stream,
                "messages": [
                    {"role": msg.role, "content": msg.content} for msg in req.messages
                ],
            }
            for req in requests
        ]
    }


def _stream_sse_events(
    events: tuple[bytes, ...],
    *,
    chunk_delay_ms: int,
    sleep: Callable[[float], None],
) -> Iterator[bytes]:
    delay_seconds = chunk_delay_ms / 1000.0
    for index, event in enumerate(events):
        if delay_seconds > 0 and index > 0:
            sleep(delay_seconds)
        yield event


class FakeLlmApplication:
    def __init__(
        self,
        engine: domain.CompletionEngine,
        model_id: str,
        *,
        sleep: Callable[[float], None] = time.sleep,
    ) -> None:
        self._engine = engine
        self._model_id = model_id
        self._sleep = sleep
        self._routes: dict[
            str,
            Callable[[str, WsgiEnviron, StartResponse], Iterable[bytes]],
        ] = {
            "/health": self._handle_health,
            "/v1/models": self._handle_models,
            "/v1/chat/completions": self._handle_completions,
            "/_control/queue": self._handle_queue,
            "/_control/reset": self._handle_reset,
            "/_control/requests": self._handle_requests,
        }

    def __call__(
        self,
        environ: WsgiEnviron,
        start_response: StartResponse,
    ) -> Iterable[bytes]:
        method = str(environ.get("REQUEST_METHOD", "GET")).upper()
        path = str(environ.get("PATH_INFO", "/"))
        handler = self._routes.get(path)
        if handler is None:
            return self._json_response(
                start_response,
                _HTTP_NOT_FOUND,
                {"error": {"message": f"Unknown route: {path}"}},
            )
        return handler(method, environ, start_response)

    def _handle_health(
        self,
        method: str,
        environ: WsgiEnviron,
        start_response: StartResponse,
    ) -> list[bytes]:
        del environ
        if method != "GET":
            return self._method_not_allowed(start_response)
        return self._json_response(
            start_response,
            _HTTP_OK,
            {"status": "ok", "model": self._model_id},
        )

    def _handle_models(
        self,
        method: str,
        environ: WsgiEnviron,
        start_response: StartResponse,
    ) -> list[bytes]:
        del environ
        if method != "GET":
            return self._method_not_allowed(start_response)
        return self._json_response(
            start_response,
            _HTTP_OK,
            {
                "object": "list",
                "data": [
                    {
                        "id": self._model_id,
                        "object": "model",
                        "owned_by": "apollo-fake-llm",
                    }
                ],
            },
        )

    def _handle_completions(
        self,
        method: str,
        environ: WsgiEnviron,
        start_response: StartResponse,
    ) -> Iterable[bytes]:
        if method != "POST":
            return self._method_not_allowed(start_response)
        try:
            payload = self._read_json_body(environ)
            request = parse_completion_request(payload, self._model_id)
        except InvalidPayloadError as error:
            return self._json_response(
                start_response,
                _HTTP_BAD_REQUEST,
                {"error": {"message": str(error)}},
            )

        result = self._engine.handle(request)
        if result.reply.status_code != _HTTP_OK:
            message = result.reply.error_message or "Scripted upstream error."
            return self._json_response(
                start_response,
                result.reply.status_code,
                {"error": {"message": message}},
            )

        if request.stream:
            headers = [
                ("Content-Type", "text/event-stream; charset=utf-8"),
                ("Cache-Control", "no-cache"),
            ]
            start_response(_status_line(_HTTP_OK), headers)
            return _stream_sse_events(
                format_sse_events(result),
                chunk_delay_ms=result.reply.chunk_delay_ms,
                sleep=self._sleep,
            )

        return self._json_response(
            start_response,
            _HTTP_OK,
            format_completion_response(result),
        )

    def _handle_queue(
        self,
        method: str,
        environ: WsgiEnviron,
        start_response: StartResponse,
    ) -> list[bytes]:
        if method != "POST":
            return self._method_not_allowed(start_response)
        try:
            payload = self._read_json_body(environ)
            replies = parse_scripted_replies(payload)
        except InvalidPayloadError as error:
            return self._json_response(
                start_response,
                _HTTP_BAD_REQUEST,
                {"error": {"message": str(error)}},
            )

        queued = self._engine.enqueue(replies)
        return self._json_response(start_response, _HTTP_OK, {"queued": queued})

    def _handle_reset(
        self,
        method: str,
        environ: WsgiEnviron,
        start_response: StartResponse,
    ) -> list[bytes]:
        del environ
        if method != "POST":
            return self._method_not_allowed(start_response)
        self._engine.reset()
        return self._json_response(start_response, _HTTP_OK, {"status": "reset"})

    def _handle_requests(
        self,
        method: str,
        environ: WsgiEnviron,
        start_response: StartResponse,
    ) -> list[bytes]:
        del environ
        if method != "GET":
            return self._method_not_allowed(start_response)
        return self._json_response(
            start_response,
            _HTTP_OK,
            format_recorded_requests(self._engine.recorded_requests()),
        )

    def _read_json_body(self, environ: WsgiEnviron) -> dict[str, object]:
        raw_length = str(environ.get("CONTENT_LENGTH", "0") or "0")
        try:
            length = int(raw_length)
        except ValueError as error:
            msg = "Invalid Content-Length header."
            raise InvalidPayloadError(msg) from error

        stream = environ.get("wsgi.input")
        if stream is None:
            msg = "Missing request body."
            raise InvalidPayloadError(msg)
        raw_bytes = stream.read(length) if length > 0 else b"{}"
        try:
            parsed: object = json.loads(raw_bytes.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError) as error:
            msg = "Request body must be valid UTF-8 JSON."
            raise InvalidPayloadError(msg) from error

        if not isinstance(parsed, dict):
            msg = "Request body must be a JSON object."
            raise InvalidPayloadError(msg)
        return {str(key): value for key, value in parsed.items()}

    def _method_not_allowed(self, start_response: StartResponse) -> list[bytes]:
        return self._json_response(
            start_response,
            _HTTP_METHOD_NOT_ALLOWED,
            {"error": {"message": "Method not allowed."}},
        )

    def _json_response(
        self,
        start_response: StartResponse,
        status_code: int,
        body: Mapping[str, object],
    ) -> list[bytes]:
        encoded = json.dumps(body).encode("utf-8")
        headers = [
            ("Content-Type", "application/json; charset=utf-8"),
            ("Content-Length", str(len(encoded))),
        ]
        start_response(_status_line(status_code), headers)
        return [encoded]


class _ThreadingWsgiServer(
    socketserver.ThreadingMixIn,
    wsgiref.simple_server.WSGIServer,
):
    daemon_threads = True


def create_server(
    host: str,
    port: int,
    app: FakeLlmApplication,
) -> wsgiref.simple_server.WSGIServer:
    return wsgiref.simple_server.make_server(
        host,
        port,
        app,
        server_class=_ThreadingWsgiServer,
    )
