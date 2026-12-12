from __future__ import annotations

import asyncio
import threading

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import hermes_turn_hooks


class _RecordingTurnHookSink:
    def __init__(self) -> None:
        self.deltas: list[tuple[str, str, str | None]] = []
        self.stream_ends: list[
            tuple[str, bool, str | None, str | None, int | None]
        ] = []
        self.api_errors: list[tuple[str, chat_domain.TurnFailure]] = []
        self.api_successes: list[tuple[str, str | None, int | None]] = []

    def on_stream_delta(
        self,
        conversation_id: str,
        delta: str,
        *,
        turn_id: str | None = None,
    ) -> None:
        self.deltas.append((conversation_id, delta, turn_id))

    def on_stream_end(
        self,
        conversation_id: str,
        *,
        finished: bool,
        error: str | None = None,
        turn_id: str | None = None,
        iteration: int | None = None,
    ) -> None:
        self.stream_ends.append(
            (conversation_id, finished, error, turn_id, iteration),
        )

    def on_api_request_error(
        self,
        conversation_id: str,
        failure: chat_domain.TurnFailure,
    ) -> None:
        self.api_errors.append((conversation_id, failure))

    def on_api_request_succeeded(
        self,
        conversation_id: str,
        *,
        turn_id: str | None = None,
        api_call_count: int | None = None,
    ) -> None:
        self.api_successes.append((conversation_id, turn_id, api_call_count))


class _CountingResolver:
    def __init__(self, mapping: dict[str, str]) -> None:
        self._mapping = mapping
        self.calls: list[str] = []

    def resolve_conversation_id(self, session_id: str) -> str | None:
        self.calls.append(session_id)
        return self._mapping.get(session_id)


class TestHermesTurnHookBridge:
    def test_should_ignore_non_apollo_surfaces_reasoning_deltas_and_empty_text(
        self,
    ) -> None:
        async def _exercise() -> list[tuple[str, str, str | None]]:
            sink = _RecordingTurnHookSink()
            resolver = _CountingResolver({"sess-1": "conv-1"})
            bridge = hermes_turn_hooks.HermesTurnHookBridge(
                session_resolver=resolver,
                session_env_reader=lambda _name: None,
            )
            bridge.bind(asyncio.get_running_loop(), sink)

            bridge.handle_stream_delta(
                surface="discord",
                session_id="sess-1",
                delta="wrong surface",
                kind="text",
            )
            bridge.handle_stream_delta(
                surface="apollo",
                session_id="sess-1",
                delta="hidden reasoning",
                kind="reasoning",
            )
            bridge.handle_stream_delta(
                surface="apollo",
                session_id="sess-1",
                delta="",
                kind="text",
            )
            bridge.handle_stream_delta(
                surface="apollo",
                session_id="sess-1",
                delta="visible text",
                kind="text",
                turn_id="turn-1",
            )
            await asyncio.sleep(0)
            bridge.unbind(sink)
            return sink.deltas

        received = asyncio.run(_exercise())

        assert received == [("conv-1", "visible text", "turn-1")]

    def test_should_prefer_session_context_and_fall_back_to_cached_resolver(
        self,
    ) -> None:
        async def _exercise() -> tuple[list[tuple[str, str, str | None]], list[str]]:
            sink = _RecordingTurnHookSink()
            env_values: dict[str, str] = {
                "HERMES_SESSION_PLATFORM": "apollo",
                "HERMES_SESSION_CHAT_ID": "conv-ctx",
            }
            resolver = _CountingResolver(
                {"sess-2": "conv-db-2", "sess-3": "conv-db-3"},
            )
            bridge = hermes_turn_hooks.HermesTurnHookBridge(
                session_resolver=resolver,
                session_env_reader=env_values.get,
                cache_capacity=2,
            )
            bridge.bind(asyncio.get_running_loop(), sink)

            bridge.handle_stream_delta(
                surface="apollo",
                session_id="sess-1",
                delta="from-context",
                kind="text",
            )
            env_values.clear()
            bridge.handle_stream_delta(
                surface="apollo",
                session_id="sess-1",
                delta="from-cache",
                kind="text",
            )
            bridge.handle_stream_delta(
                surface="apollo",
                session_id="sess-2",
                delta="from-db-first",
                kind="text",
            )
            bridge.handle_stream_delta(
                surface="apollo",
                session_id="sess-2",
                delta="from-db-cached",
                kind="text",
            )
            bridge.handle_stream_delta(
                surface="apollo",
                session_id="sess-3",
                delta="evicts-oldest",
                kind="text",
            )
            await asyncio.sleep(0)
            return sink.deltas, resolver.calls

        received, calls = asyncio.run(_exercise())

        assert received == [
            ("conv-ctx", "from-context", None),
            ("conv-ctx", "from-cache", None),
            ("conv-db-2", "from-db-first", None),
            ("conv-db-2", "from-db-cached", None),
            ("conv-db-3", "evicts-oldest", None),
        ]
        assert calls == ["sess-2", "sess-3"]

    def test_should_deliver_deltas_in_fifo_order_from_worker_thread_and_ignore_unbound(
        self,
    ) -> None:
        async def _exercise() -> list[tuple[str, str, str | None]]:
            sink = _RecordingTurnHookSink()
            bridge = hermes_turn_hooks.HermesTurnHookBridge(
                session_resolver=_CountingResolver({"sess-t": "conv-thread"}),
                session_env_reader=lambda _name: None,
            )
            bridge.handle_stream_delta(
                surface="apollo",
                session_id="sess-t",
                delta="dropped-before-bind",
            )
            bridge.bind(asyncio.get_running_loop(), sink)

            chunks = ["Hello ", "world ", "🚀", "\nline 2"]

            def _worker() -> None:
                for chunk in chunks:
                    bridge.handle_stream_delta(
                        surface="apollo",
                        session_id="sess-t",
                        delta=chunk,
                        turn_id="turn-42",
                    )

            worker = threading.Thread(target=_worker)
            worker.start()
            worker.join(timeout=5.0)
            await asyncio.sleep(0)

            bridge.unbind(sink)
            bridge.handle_stream_delta(
                surface="apollo",
                session_id="sess-t",
                delta="dropped-after-unbind",
            )
            await asyncio.sleep(0)
            return sink.deltas

        received = asyncio.run(_exercise())

        assert received == [
            ("conv-thread", "Hello ", "turn-42"),
            ("conv-thread", "world ", "turn-42"),
            ("conv-thread", "🚀", "turn-42"),
            ("conv-thread", "\nline 2", "turn-42"),
        ]

    def test_should_forward_stream_end_and_filter_non_apollo_surfaces(
        self,
    ) -> None:
        async def _exercise() -> list[
            tuple[str, bool, str | None, str | None, int | None]
        ]:
            sink = _RecordingTurnHookSink()
            bridge = hermes_turn_hooks.HermesTurnHookBridge(
                session_resolver=_CountingResolver({"sess-1": "conv-1"}),
                session_env_reader=lambda _name: None,
            )
            bridge.bind(asyncio.get_running_loop(), sink)

            bridge.handle_stream_end(
                surface="discord",
                session_id="sess-1",
                finished=False,
                error="wrong surface",
            )
            bridge.handle_stream_end(
                surface="apollo",
                session_id="sess-1",
                finished=False,
                error="stream timed out",
                turn_id="turn-7",
                iteration=2,
            )
            bridge.handle_stream_end(
                surface="apollo",
                session_id="sess-1",
                finished=True,
                error=None,
                turn_id="turn-7",
                iteration=2,
            )
            bridge.handle_stream_end(
                surface="apollo",
                session_id="sess-1",
                error="error without finished flag",
                turn_id="turn-7",
                iteration=3,
            )
            await asyncio.sleep(0)
            return sink.stream_ends

        received = asyncio.run(_exercise())

        assert received == [
            ("conv-1", False, "stream timed out", "turn-7", 2),
            ("conv-1", True, None, "turn-7", 2),
            ("conv-1", False, "error without finished flag", "turn-7", 3),
        ]

    def test_should_forward_api_request_error_and_format_fallbacks_cleanly(
        self,
    ) -> None:
        async def _exercise() -> list[tuple[str, chat_domain.TurnFailure]]:
            sink = _RecordingTurnHookSink()
            env_values: dict[str, str] = {
                "HERMES_SESSION_PLATFORM": "apollo",
                "HERMES_SESSION_CHAT_ID": "conv-err",
            }
            bridge = hermes_turn_hooks.HermesTurnHookBridge(
                session_resolver=_CountingResolver({"sess-1": "conv-fallback"}),
                session_env_reader=env_values.get,
            )
            bridge.bind(asyncio.get_running_loop(), sink)

            bridge.handle_api_request_error(
                platform="telegram",
                session_id="sess-1",
                error={"type": "APIStatusError", "message": "ignored"},
            )
            bridge.handle_api_request_error(
                platform="apollo",
                session_id="sess-1",
                turn_id="turn-1",
                api_call_count=1,
                status_code=503,
                reason="overloaded",
                retryable=True,
                error={
                    "type": "InternalServerError",
                    "message": "Error code: 503 -\n  upstream overloaded 🔥",
                },
            )
            bridge.handle_api_request_error(
                platform="",
                session_id="sess-1",
                turn_id="turn-1",
                api_call_count=2,
                status_code=429,
                reason="rate_limit",
                retryable=False,
                error={"type": "   ", "message": ""},
            )
            bridge.handle_api_request_error(
                platform="apollo",
                session_id="sess-1",
                turn_id="turn-1",
                api_call_count=3,
                error={"type": "ContentPolicyBlocked", "message": ""},
            )
            bridge.handle_api_request_error(
                platform="apollo",
                session_id="sess-1",
                turn_id="turn-1",
                api_call_count=4,
            )
            await asyncio.sleep(0)
            return sink.api_errors

        received = asyncio.run(_exercise())

        assert received == [
            (
                "conv-err",
                chat_domain.TurnFailure(
                    source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                    message="Error code: 503 - upstream overloaded 🔥",
                    reason="overloaded",
                    status_code=503,
                    retryable=True,
                    turn_id="turn-1",
                    api_call_count=1,
                ),
            ),
            (
                "conv-err",
                chat_domain.TurnFailure(
                    source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                    message="HTTP 429: rate_limit",
                    reason="rate_limit",
                    status_code=429,
                    retryable=False,
                    turn_id="turn-1",
                    api_call_count=2,
                ),
            ),
            (
                "conv-err",
                chat_domain.TurnFailure(
                    source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                    message="ContentPolicyBlocked",
                    reason=None,
                    status_code=None,
                    retryable=None,
                    turn_id="turn-1",
                    api_call_count=3,
                ),
            ),
            (
                "conv-err",
                chat_domain.TurnFailure(
                    source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                    message=chat_domain.DEFAULT_API_ERROR_MESSAGE,
                    reason=None,
                    status_code=None,
                    retryable=None,
                    turn_id="turn-1",
                    api_call_count=4,
                ),
            ),
        ]

    def test_should_forward_post_api_request_only_for_apollo_platform(self) -> None:
        async def _exercise() -> list[tuple[str, str | None, int | None]]:
            sink = _RecordingTurnHookSink()
            bridge = hermes_turn_hooks.HermesTurnHookBridge(
                session_resolver=_CountingResolver({"sess-ok": "conv-ok"}),
                session_env_reader=lambda _name: None,
            )
            bridge.bind(asyncio.get_running_loop(), sink)

            bridge.handle_post_api_request(
                platform="cli",
                session_id="sess-ok",
                turn_id="turn-1",
                api_call_count=1,
            )
            bridge.handle_post_api_request(
                platform="apollo",
                session_id="sess-ok",
                turn_id="turn-1",
                api_call_count=2,
            )
            await asyncio.sleep(0)
            return sink.api_successes

        received = asyncio.run(_exercise())

        assert received == [("conv-ok", "turn-1", 2)]
