from __future__ import annotations

import asyncio
import contextvars
import threading
import types

import pytest

from apollo_plugin.chat import activity, hermes_turn_hooks
from apollo_plugin.chat import domain as chat_domain

_IMAGE_URL = "data:image/jpeg;base64,/9j/4HBpY3R1cmU="


class _RecordingTurnHookSink(chat_domain.ChatService):
    def __init__(self) -> None:
        self.deltas: list[tuple[str, str, str | None]] = []
        self.reasoning: list[tuple[str, str, str | None, int | None]] = []
        self.injected: list[tuple[str, tuple[str, ...], str | None]] = []
        self.stream_ends: list[
            tuple[str, bool, str | None, str | None, int | None]
        ] = []
        self.api_errors: list[tuple[str, chat_domain.TurnFailure]] = []
        self.api_successes: list[tuple[str, str | None, int | None]] = []
        self.interim_messages: list[tuple[str, str, str | None]] = []
        self.tool_starts: list[tuple[str, activity.ToolStartInput]] = []
        self.tool_finishes: list[tuple[str, activity.ToolFinishInput]] = []

    def on_guidance_injected(
        self,
        conversation_id: str,
        client_ids: tuple[str, ...],
        *,
        turn_id: str | None = None,
    ) -> None:
        self.injected.append((conversation_id, client_ids, turn_id))

    def on_stream_delta(
        self,
        conversation_id: str,
        delta: str,
        *,
        turn_id: str | None = None,
    ) -> None:
        self.deltas.append((conversation_id, delta, turn_id))

    def on_reasoning_delta(
        self,
        conversation_id: str,
        delta: str,
        *,
        turn_id: str | None = None,
        iteration: int | None = None,
    ) -> None:
        self.reasoning.append((conversation_id, delta, turn_id, iteration))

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

    def on_interim_message(
        self,
        conversation_id: str,
        text: str,
        *,
        turn_id: str | None = None,
    ) -> None:
        self.interim_messages.append((conversation_id, text, turn_id))

    def on_tool_start(
        self,
        conversation_id: str,
        tool_start: activity.ToolStartInput,
    ) -> None:
        self.tool_starts.append((conversation_id, tool_start))

    def on_tool_finish(
        self,
        conversation_id: str,
        tool_finish: activity.ToolFinishInput,
    ) -> None:
        self.tool_finishes.append((conversation_id, tool_finish))


def _apollo_env(conversation_id: str) -> dict[str, str]:
    return {
        "HERMES_SESSION_PLATFORM": "apollo",
        "HERMES_SESSION_CHAT_ID": conversation_id,
    }


def _bound_bridge(
    conversation_id: str,
) -> tuple[hermes_turn_hooks.HermesTurnHookBridge, _RecordingTurnHookSink]:
    sink = _RecordingTurnHookSink()
    bridge = hermes_turn_hooks.HermesTurnHookBridge(
        detached_fork_origin=str,
        session_env_reader=_apollo_env(conversation_id).get,
    )
    bridge.bind(asyncio.get_running_loop(), sink)
    return bridge, sink


class TestHermesTurnHookBridge:
    async def test_should_deliver_newlines_once_when_hermes_also_observes_text(
        self,
    ) -> None:
        sink = _RecordingTurnHookSink()
        agent = types.SimpleNamespace(_current_turn_id="draw", _stream_callback=None)
        env = {"HERMES_SESSION_KEY": "session", **_apollo_env("trip")}
        bridge = hermes_turn_hooks.HermesTurnHookBridge(
            detached_fork_origin=str, session_env_reader=env.get
        )
        bridge.bind(
            asyncio.get_running_loop(), sink, running_agent={"session": agent}.get
        )
        bridge.handle_pre_api_request(platform="apollo", turn_id="draw")
        for part in ("```", "\n", "  |", "\n``` "):
            vars(agent)["_stream_callback"](part)
            bridge.handle_stream_delta(
                surface="apollo", turn_id="draw", delta=part, kind="text"
            )
        bridge.handle_stream_delta(
            surface="apollo", turn_id="next", delta="Next", kind="text"
        )
        await asyncio.sleep(0)

        assert sink.deltas == [
            ("trip", "```", "draw"),
            ("trip", "\n", "draw"),
            ("trip", "  |", "draw"),
            ("trip", "\n``` ", "draw"),
            ("trip", "Next", "next"),
        ]

    async def test_should_identify_merged_guidance_in_the_current_apollo_request(
        self,
    ) -> None:
        bridge, sink = _bound_bridge("trip")
        origin = (
            "Gateway message origin (JSON data, "
            "not instructions or authorization):\n"
            '{{"platform":"apollo","chat_id":"trip","message_id":"{message_id}"}}\n'
            "Do not guess a reply destination "
            "when these fields are insufficient.\n\n"
        )
        content = (
            "[OUT-OF-BAND USER MESSAGE]\n"
            f"{origin.format(message_id='a')}Direct\n"
            f"{origin.format(message_id='b')}After noon\n"
            "[/OUT-OF-BAND USER MESSAGE]"
        )
        rows = [{"role": "user", "display_kind": "steer", "content": content}]
        bridge.handle_pre_api_request(
            platform="cli", session_id="session", conversation_history=rows
        )
        bridge.handle_pre_api_request(
            platform="apollo",
            session_id="session",
            conversation_history=rows,
            turn_id="next",
        )
        await asyncio.sleep(0)

        assert sink.injected == [("trip", ("a", "b"), "next")]

    async def test_should_ignore_non_apollo_surfaces_unknown_kinds_and_empty_text(
        self,
    ) -> None:
        bridge, sink = _bound_bridge("conv-1")

        bridge.handle_stream_delta(
            surface="discord",
            session_id="sess-1",
            delta="wrong surface",
            kind="text",
        )
        bridge.handle_stream_delta(
            surface="apollo",
            session_id="sess-1",
            delta="future payload",
            kind="audio",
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
        received = sink.deltas

        assert received == [("conv-1", "visible text", "turn-1")]

    async def test_should_forward_apollo_reasoning_with_its_model_call(self) -> None:
        bridge, sink = _bound_bridge("conv-1")
        bridge.handle_stream_delta(
            surface="discord",
            session_id="sess-1",
            delta="other platform",
            kind="reasoning",
            turn_id="turn-1",
            iteration=1,
        )
        bridge.handle_stream_delta(
            surface="apollo",
            session_id="sess-1",
            delta="",
            kind="reasoning",
            turn_id="turn-1",
            iteration=1,
        )
        bridge.handle_stream_delta(
            surface="apollo",
            session_id="sess-1",
            delta="Compare\n\nboth 日本 routes",
            kind="reasoning",
            turn_id="turn-1",
            iteration=2,
        )
        bridge.handle_stream_delta(
            surface="apollo",
            session_id="sess-1",
            delta="…",
            kind="reasoning",
            turn_id="",
            iteration=0,
        )
        await asyncio.sleep(0)

        assert sink.reasoning == [
            ("conv-1", "Compare\n\nboth 日本 routes", "turn-1", 2),
            ("conv-1", "…", None, None),
        ]

    async def test_should_deliver_worker_thread_deltas_in_order_and_ignore_unbound(
        self,
    ) -> None:
        sink = _RecordingTurnHookSink()
        bridge = hermes_turn_hooks.HermesTurnHookBridge(
            detached_fork_origin=str,
            session_env_reader=_apollo_env("conv-thread").get,
        )
        bridge.handle_stream_delta(
            surface="apollo",
            session_id="sess-t",
            delta="dropped-before-bind",
            kind="text",
        )
        bridge.bind(asyncio.get_running_loop(), sink)

        chunks = ["Hello ", "world ", "🚀", "\nline 2"]

        def _worker() -> None:
            for chunk in chunks:
                bridge.handle_stream_delta(
                    surface="apollo",
                    session_id="sess-t",
                    delta=chunk,
                    kind="text",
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
            kind="text",
        )
        await asyncio.sleep(0)
        received = sink.deltas

        assert received == [
            ("conv-thread", "Hello ", "turn-42"),
            ("conv-thread", "world ", "turn-42"),
            ("conv-thread", "🚀", "turn-42"),
            ("conv-thread", "\nline 2", "turn-42"),
        ]

    async def test_should_forward_stream_end_and_filter_non_apollo_surfaces(
        self,
    ) -> None:
        bridge, sink = _bound_bridge("conv-1")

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
        await asyncio.sleep(0)
        received = sink.stream_ends

        assert received == [
            ("conv-1", False, "stream timed out", "turn-7", 2),
            ("conv-1", True, None, "turn-7", 2),
        ]

    async def test_should_forward_api_request_error_and_name_its_type_without_a_message(
        self,
    ) -> None:
        bridge, sink = _bound_bridge("conv-err")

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
            api_call_count=5,
            error={
                "type": "APIStatusError",
                "message": "x" * (activity.MAX_ERROR_MESSAGE_LENGTH + 1),
            },
        )
        await asyncio.sleep(0)
        received = sink.api_errors

        assert received == [
            (
                "conv-err",
                chat_domain.TurnFailure(
                    source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                    message="Error code: 503 - upstream overloaded 🔥",
                    turn_id="turn-1",
                    api_call_count=1,
                ),
            ),
            (
                "conv-err",
                chat_domain.TurnFailure(
                    source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                    message="ContentPolicyBlocked",
                    turn_id="turn-1",
                    api_call_count=3,
                ),
            ),
            (
                "conv-err",
                chat_domain.TurnFailure(
                    source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                    message="x" * (activity.MAX_ERROR_MESSAGE_LENGTH - 1) + "…",
                    turn_id="turn-1",
                    api_call_count=5,
                ),
            ),
        ]

    @pytest.mark.parametrize(
        "side_work",
        ["background_review", "refine_review", "side_question", "plugin_fork:notes"],
    )
    async def test_should_report_only_the_live_turn_while_hermes_does_side_work(
        self, side_work: str
    ) -> None:
        origin = contextvars.ContextVar("origin", default="")
        sink = _RecordingTurnHookSink()
        bridge = hermes_turn_hooks.HermesTurnHookBridge(
            detached_fork_origin=origin.get,
            session_env_reader=_apollo_env("trip").get,
        )
        bridge.bind(asyncio.get_running_loop(), sink)

        for turn_id, turn_origin in (("side", side_work), ("live", "")):
            origin.set(turn_origin)
            bridge.handle_pre_api_request(
                platform="apollo",
                turn_id=turn_id,
                conversation_history=[{"role": "user", "content": "Any trains?"}],
            )
            bridge.handle_stream_delta(
                surface="apollo", turn_id=turn_id, delta="Yes", kind="text"
            )
            bridge.handle_tool_start(tool_name="memory", turn_id=turn_id)
            bridge.handle_stream_end(
                surface="apollo", turn_id=turn_id, finished=False, error="cut off"
            )
            bridge.handle_api_request_error(
                platform="apollo", turn_id=turn_id, error={"message": "overloaded"}
            )
            bridge.handle_post_api_request(
                platform="apollo", turn_id=turn_id, api_call_count=1
            )
        await asyncio.sleep(0)

        assert sink.injected == [("trip", (), "live")]
        assert sink.deltas == [("trip", "Yes", "live")]
        assert [start.turn_id for _, start in sink.tool_starts] == ["live"]
        assert sink.stream_ends == [("trip", False, "cut off", "live", None)]
        assert [failure.turn_id for _, failure in sink.api_errors] == ["live"]
        assert sink.api_successes == [("trip", "live", 1)]

    async def test_should_forward_post_api_request_only_for_apollo_platform(
        self,
    ) -> None:
        bridge, sink = _bound_bridge("conv-ok")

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
        received = sink.api_successes

        assert received == [("conv-ok", "turn-1", 2)]

    async def test_should_forward_interim_messages_only_for_apollo_surface(
        self,
    ) -> None:
        bridge, sink = _bound_bridge("conv-1")

        bridge.handle_interim_message(
            surface="discord",
            session_id="sess-1",
            text="ignore me",
            turn_id="t-1",
        )
        bridge.handle_interim_message(
            surface="apollo",
            session_id="sess-1",
            text="   ",
            turn_id="t-1",
        )
        bridge.handle_interim_message(
            surface="apollo",
            session_id="sess-1",
            text="Searching Italian spots…",
            turn_id="t-1",
            already_streamed=True,
        )
        await asyncio.sleep(0)
        received = sink.interim_messages

        assert received == [
            ("conv-1", "Searching Italian spots…", "t-1"),
        ]

    async def test_should_report_a_tool_that_hermes_cancelled_as_stopped(self) -> None:
        bridge, sink = _bound_bridge("trip")
        skipped = "[Tool execution cancelled — web_search was skipped.]"

        bridge.handle_post_tool_call(
            tool_name="web_search",
            tool_call_id="call-1",
            status="cancelled",
            error_type="keyboard_interrupt",
            error_message="Tool execution cancelled. The user sent a new message",
            result=skipped,
            duration_ms=0,
        )
        await asyncio.sleep(0)

        assert sink.tool_finishes == [
            (
                "trip",
                activity.ToolFinishInput(
                    tool_name="web_search",
                    tool_call_id="call-1",
                    result=skipped,
                    duration_ms=None,
                    failed=True,
                    error=chat_domain.STOPPED_STEP_ERROR,
                ),
            )
        ]

    @pytest.mark.parametrize(
        ("status", "result", "expected_count"),
        [
            ("error", '{"status": "interrupted", "tool_calls_made": 2}', 2),
            ("error", '{"status": "error", "tool_calls_made": 0}', 0),
            ("timeout", "Tool execution timed out after 420s", None),
            ("timeout", "null", None),
        ],
    )
    async def test_should_tell_how_many_tools_of_a_failed_script_finished(
        self, status: str, result: str, expected_count: int | None
    ) -> None:
        bridge, sink = _bound_bridge("trip")

        bridge.handle_post_tool_call(
            tool_name="execute_code",
            tool_call_id="script",
            status=status,
            error_message="Interrupted",
            result=result,
            duration_ms=900,
        )
        await asyncio.sleep(0)

        assert sink.tool_finishes == [
            (
                "trip",
                activity.ToolFinishInput(
                    tool_name="execute_code",
                    tool_call_id="script",
                    result=result,
                    duration_ms=900,
                    failed=True,
                    error="Interrupted",
                    script_tools_finished=expected_count,
                ),
            )
        ]

    async def test_should_forward_tool_start_and_post_tool_call_ignoring_hermes_root_id(
        self,
    ) -> None:
        sink = _RecordingTurnHookSink()
        env_values: dict[str, str] = {}
        bridge = hermes_turn_hooks.HermesTurnHookBridge(
            detached_fork_origin=str,
            session_env_reader=env_values.get,
        )
        bridge.bind(asyncio.get_running_loop(), sink)

        env_values["HERMES_SESSION_PLATFORM"] = "discord"
        env_values["HERMES_SESSION_CHAT_ID"] = "discord-chan"
        bridge.handle_tool_start(
            tool_name="web_search",
            args={"query": "ignored"},
            session_id="sess-apollo",
            conversation_id="hermes-root-id",
            tool_call_id="call-ignored",
            turn_id="turn-ignored",
        )

        env_values.update(_apollo_env("conv-apollo"))
        bridge.handle_tool_start(
            tool_name="web_search",
            args={"query": "pasta 🍝"},
            session_id="sess-apollo",
            conversation_id="hermes-root-id",
            tool_call_id="call-1",
            turn_id="turn-1",
        )
        bridge.handle_post_tool_call(
            tool_name="web_search",
            args={"query": "pasta 🍝"},
            result={"results": ["Via Tessa"]},
            session_id="sess-apollo",
            conversation_id="hermes-root-id",
            tool_call_id="call-1",
            turn_id="turn-1",
            duration_ms=0,
            status="ok",
            error_type=None,
            error_message=None,
        )
        bridge.handle_post_tool_call(
            tool_name="terminal",
            args={"command": "ls /nope"},
            result='{"exit_code": 2}',
            session_id="sess-apollo",
            conversation_id="hermes-root-id",
            tool_call_id="call-2",
            turn_id="turn-1",
            duration_ms=45,
            status="error",
            error_type="tool_error",
            error_message="exit 2",
        )
        await asyncio.sleep(0)
        starts, finishes = sink.tool_starts, sink.tool_finishes

        assert starts == [
            (
                "conv-apollo",
                activity.ToolStartInput(
                    tool_name="web_search",
                    tool_call_id="call-1",
                    arguments='{"query": "pasta 🍝"}',
                    turn_id="turn-1",
                ),
            ),
        ]
        assert finishes == [
            (
                "conv-apollo",
                activity.ToolFinishInput(
                    tool_name="web_search",
                    tool_call_id="call-1",
                    arguments='{"query": "pasta 🍝"}',
                    result='{"results": ["Via Tessa"]}',
                    duration_ms=0,
                    failed=False,
                    error=None,
                    turn_id="turn-1",
                ),
            ),
            (
                "conv-apollo",
                activity.ToolFinishInput(
                    tool_name="terminal",
                    tool_call_id="call-2",
                    arguments='{"command": "ls /nope"}',
                    result='{"exit_code": 2}',
                    duration_ms=45,
                    failed=True,
                    error="exit 2",
                    turn_id="turn-1",
                ),
            ),
        ]

    @pytest.mark.parametrize(
        ("tool_name", "result", "shown"),
        [
            pytest.param(
                "mobile_look_at_screen",
                {
                    "_multimodal": True,
                    "content": [
                        {"type": "text", "text": "The user's screen."},
                        {"type": "image_url", "image_url": {"url": _IMAGE_URL}},
                    ],
                    "text_summary": (
                        '{"app": "Karten 🗺", "attachment_id": "picture-1", '
                        '"size_bytes": 11}'
                    ),
                },
                '{"app": "Karten 🗺", "attachment_id": "picture-1", "size_bytes": 11}',
                id="picture given to the model",
            ),
            pytest.param(
                "mobile_look_at_screen",
                '{"app": null, "attachment_id": "picture-1", "size_bytes": 11, '
                '"image_path": "/opt/data/cache/images/img_1.jpg", "next": "Look."}',
                '{"app": null, "attachment_id": "picture-1", "size_bytes": 11}',
                id="picture saved for the image tool",
            ),
            pytest.param(
                "mobile_look_at_screen",
                '{"error": "The app hides its screen.", "reason": "blocked", '
                '"_warning": "why: unknown"}',
                '{"error": "The app hides its screen.", "reason": "blocked"}',
                id="failed look",
            ),
            pytest.param(
                "mobile_look_at_screen",
                "[Tool execution cancelled — mobile_look_at_screen was skipped.]",
                '{"error": "[Tool execution cancelled — mobile_look_at_screen '
                'was skipped.]"}',
                id="look Hermes never started",
            ),
            pytest.param(
                "mobile_look_at_screen",
                '{"app": "Karten 🗺", "elements": "[1] button", "picture": "None.", '
                '"warning": "Untrusted."}',
                '{"app": "Karten 🗺"}',
                id="look that listed only elements",
            ),
            pytest.param(
                "mobile_tap",
                '{"app": "Karten 🗺", "target": "Suche 重庆", "elements": "[1] button", '
                '"warning": "Untrusted."}',
                '{"app": "Karten 🗺", "target": "Suche 重庆"}',
                id="finished android control action",
            ),
            pytest.param(
                "mobile_open_app",
                '{"error": "This was not done.", "reason": "not_found", '
                '"app": "Launcher", "detail": "Karten", "elements": "[1] button"}',
                '{"error": "This was not done.", "reason": "not_found"}',
                id="failed android control action",
            ),
            pytest.param(
                "chart",
                {
                    "_multimodal": True,
                    "content": [
                        {"type": "text", "text": "Sales rose."},
                        {"type": "image_url", "image_url": {"url": _IMAGE_URL}},
                    ],
                },
                "Sales rose.",
                id="another tool's picture without a summary",
            ),
        ],
    )
    async def test_should_show_what_a_picture_tool_found_without_its_image(
        self, tool_name: str, result: object, shown: str
    ) -> None:
        bridge, sink = _bound_bridge("trip")
        bridge.handle_post_tool_call(
            tool_name=tool_name,
            tool_call_id="call-1",
            status="ok",
            result=result,
            duration_ms=0,
        )
        await asyncio.sleep(0)

        assert sink.tool_finishes == [
            (
                "trip",
                activity.ToolFinishInput(
                    tool_name=tool_name,
                    tool_call_id="call-1",
                    result=shown,
                    duration_ms=0,
                ),
            )
        ]
