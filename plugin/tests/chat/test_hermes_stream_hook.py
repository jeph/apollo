from __future__ import annotations

import asyncio
import threading

from apollo_plugin.chat import hermes_stream_hook


class _RecordingDeltaSink:
    def __init__(self) -> None:
        self.received: list[tuple[str, str, str | None]] = []

    def on_stream_delta(
        self,
        conversation_id: str,
        delta: str,
        *,
        turn_id: str | None = None,
    ) -> None:
        self.received.append((conversation_id, delta, turn_id))


class _CountingResolver:
    def __init__(self, mapping: dict[str, str]) -> None:
        self._mapping = mapping
        self.calls: list[str] = []

    def resolve_conversation_id(self, session_id: str) -> str | None:
        self.calls.append(session_id)
        return self._mapping.get(session_id)


class TestStreamDeltaBridge:
    def test_should_ignore_non_apollo_surfaces_reasoning_deltas_and_empty_text(
        self,
    ) -> None:
        async def _exercise() -> list[tuple[str, str, str | None]]:
            sink = _RecordingDeltaSink()
            resolver = _CountingResolver({"sess-1": "conv-1"})
            bridge = hermes_stream_hook.StreamDeltaBridge(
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
            return sink.received

        received = asyncio.run(_exercise())

        assert received == [("conv-1", "visible text", "turn-1")]

    def test_should_prefer_session_context_and_fall_back_to_cached_resolver(
        self,
    ) -> None:
        async def _exercise() -> tuple[list[tuple[str, str, str | None]], list[str]]:
            sink = _RecordingDeltaSink()
            env_values: dict[str, str] = {
                "HERMES_SESSION_PLATFORM": "apollo",
                "HERMES_SESSION_CHAT_ID": "conv-ctx",
            }
            resolver = _CountingResolver(
                {"sess-2": "conv-db-2", "sess-3": "conv-db-3"},
            )
            bridge = hermes_stream_hook.StreamDeltaBridge(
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
            return sink.received, resolver.calls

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
            sink = _RecordingDeltaSink()
            bridge = hermes_stream_hook.StreamDeltaBridge(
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

            thread = threading.Thread(target=_worker)
            thread.start()
            thread.join(timeout=2.0)
            await asyncio.sleep(0)

            bridge.unbind(sink)
            bridge.handle_stream_delta(
                surface="apollo",
                session_id="sess-t",
                delta="dropped-after-unbind",
            )
            await asyncio.sleep(0)
            return sink.received

        received = asyncio.run(_exercise())

        assert received == [
            ("conv-thread", "Hello ", "turn-42"),
            ("conv-thread", "world ", "turn-42"),
            ("conv-thread", "🚀", "turn-42"),
            ("conv-thread", "\nline 2", "turn-42"),
        ]
