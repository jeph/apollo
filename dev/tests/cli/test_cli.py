from __future__ import annotations

import io
import json
import pathlib
from typing import TYPE_CHECKING

import pytest

from apollo_dev.cli import app, parser
from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.llm import domain as llm_domain
from apollo_dev.mac import cost as mac_cost
from apollo_dev.mac import domain as mac_domain
from apollo_dev.pip import cost_domain as pip_cost_domain
from apollo_dev.real_voice import domain as real_voice_domain
from apollo_dev.skydive import domain as skydive_domain
from apollo_dev.voice import domain as voice_domain
from apollo_dev.voice_cases import domain as voice_cases_domain
from tests.stack import fakes as stack_fakes

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping

    from apollo_dev.device import domain as device_domain
    from apollo_dev.stack import domain as stack_domain


class FakeLlmClient:
    def __init__(self) -> None:
        self.queued_batches: list[tuple[llm_domain.ScriptedReply, ...]] = []

    def health(self) -> llm_domain.LlmHealth:
        return llm_domain.LlmHealth(status="ok", model="fake-gpt")

    def models(self) -> tuple[llm_domain.ModelInfo, ...]:
        return (
            llm_domain.ModelInfo(
                id="fake-gpt",
                object="model",
                owned_by="apollo-fake-llm",
            ),
        )

    def queue_replies(
        self,
        replies: tuple[llm_domain.ScriptedReply, ...],
    ) -> llm_domain.QueueResult:
        self.queued_batches.append(replies)
        return llm_domain.QueueResult(queued=len(replies))

    def recorded_requests(self) -> tuple[llm_domain.RecordedRequest, ...]:
        return (
            llm_domain.RecordedRequest(
                model="fake-gpt",
                stream=True,
                messages=(llm_domain.RecordedMessage(role="user", content="Hello"),),
            ),
        )

    def reset(self) -> llm_domain.ResetResult:
        return llm_domain.ResetResult(status="reset")


def voice_call(call_id: str) -> voice_domain.VoiceCall:
    return voice_domain.VoiceCall(
        id=call_id,
        state="ended",
        ended_by="client_request",
        headers={"authorization": False},
        session={"model": "gpt-live"},
        audio=voice_domain.ReceivedAudio(2.0, 1.5, 0.25),
        received=(voice_domain.LoggedMessage(1.5, {"type": "session.close"}),),
        sent=(),
    )


class FakeVoiceClient:
    def __init__(self) -> None:
        self.queued: list[Mapping[str, object]] = []
        self.allowances: list[voice_domain.Allowance] = []
        self.queued_checks: list[voice_domain.Check] = []

    def health(self) -> voice_domain.VoiceHealth:
        return voice_domain.VoiceHealth(status="ok")

    def queue_scripts(
        self,
        scripts: tuple[Mapping[str, object], ...],
    ) -> voice_domain.QueueResult:
        self.queued.extend(scripts)
        return voice_domain.QueueResult(queued=len(self.queued))

    def set_allowance(
        self,
        allowance: voice_domain.Allowance,
    ) -> voice_domain.Allowance:
        self.allowances.append(allowance)
        return allowance

    def queue_check(self, check: voice_domain.Check) -> voice_domain.QueueResult:
        self.queued_checks.append(check)
        return voice_domain.QueueResult(queued=len(self.queued_checks))

    def checks(self) -> tuple[voice_domain.AskedCheck, ...]:
        return (voice_domain.AskedCheck("luna", "At 8:15.", {}),)

    def reset(self) -> voice_domain.ResetResult:
        return voice_domain.ResetResult(status="reset")

    def cue(self) -> voice_domain.CueResult:
        return voice_domain.CueResult(call_id="rtc_1")

    def calls(self) -> tuple[voice_domain.VoiceCall, ...]:
        return (voice_call("rtc_1"), voice_call("rtc_2"))

    def audio(self, call_id: str) -> bytes:
        return f"RIFF {call_id}".encode()


def skydive_session(session_id: str) -> skydive_domain.Session:
    return skydive_domain.Session(
        id=session_id,
        state="active",
        ended_by=None,
        platform="windows",
        audio=voice_domain.ReceivedAudio(2.0, 1.5, 0.25),
        pictures=skydive_domain.SeenPictures(
            skydive_domain.Size(698, 1568), 0, 0, 0, 0, latest=None
        ),
        commands=(
            skydive_domain.Command("cmd_1", {"type": "computer.stop"}, "succeeded"),
        ),
        tools=(),
        headers={"authorization": False},
        session={"type": "skydive"},
        received=(),
        sent=(voice_domain.LoggedMessage(0.5, {"type": "session.created"}),),
    )


class FakeSkydiveClient:
    def __init__(self) -> None:
        self.queued: list[Mapping[str, object]] = []

    def queue_scripts(
        self, scripts: tuple[Mapping[str, object], ...]
    ) -> voice_domain.QueueResult:
        self.queued.extend(scripts)
        return voice_domain.QueueResult(queued=len(self.queued))

    def cue(self) -> skydive_domain.CueResult:
        return skydive_domain.CueResult(session_id="rtc_2")

    def reset(self) -> voice_domain.ResetResult:
        return voice_domain.ResetResult(status="reset")

    def sessions(self) -> tuple[skydive_domain.Session, ...]:
        return (skydive_session("rtc_1"), skydive_session("rtc_2"))

    def first_picture(self, session_id: str) -> bytes:
        return f"first PNG {session_id}".encode()

    def latest_picture(self, session_id: str) -> bytes:
        return f"PNG {session_id}".encode()


def _run_skydive(
    *arguments: str, stdin_text: str = ""
) -> tuple[object, FakeSkydiveClient, list[str]]:
    client = FakeSkydiveClient()
    urls: list[str] = []

    def skydive_factory(base_url: str) -> skydive_domain.FakeSkydiveClient:
        urls.append(base_url)
        return client

    stdout = io.StringIO()
    cli_app = app.CliApp(
        controllers=app.Controllers(
            stack=_stack_controller(_compose()),
            create_device=_no_device,
            create_llm=lambda _: FakeLlmClient(),
            create_voice=lambda _: FakeVoiceClient(),
            create_skydive=skydive_factory,
            create_mac=_no_mac,
        ),
        voice_runners=app.VoiceRunners(_serve_no_calls, lambda _, __: 0),
        streams=app.Streams(io.StringIO(stdin_text), stdout, io.StringIO()),
    )
    assert cli_app.execute(parser.parse_args(["skydive", *arguments])) == 0
    return json.loads(stdout.getvalue()), client, urls


def _run_voice(
    *arguments: str,
    stdin_text: str = "",
) -> tuple[object, FakeVoiceClient, list[str]]:
    compose = _compose()
    client = FakeVoiceClient()
    urls: list[str] = []

    def voice_factory(base_url: str) -> voice_domain.FakeVoiceClient:
        urls.append(base_url)
        return client

    stdout = io.StringIO()
    cli_app = app.CliApp(
        controllers=app.Controllers(
            stack=_stack_controller(compose),
            create_device=_no_device,
            create_mac=_no_mac,
            create_llm=lambda _: FakeLlmClient(),
            create_voice=voice_factory,
            create_skydive=_no_skydive,
        ),
        voice_runners=app.VoiceRunners(_serve_no_calls, lambda _, __: 0),
        streams=app.Streams(io.StringIO(stdin_text), stdout, io.StringIO()),
    )
    assert cli_app.execute(parser.parse_args(["voice", *arguments])) == 0
    return json.loads(stdout.getvalue()), client, urls


def _no_skydive(_base_url: str) -> skydive_domain.FakeSkydiveClient:
    return FakeSkydiveClient()


def _no_device() -> device_domain.DeviceController:
    msg = "This test has no device."
    raise AssertionError(msg)


def _no_mac() -> mac_domain.MacController:
    msg = "This test has no Mac VM."
    raise AssertionError(msg)


def _serve_no_calls(
    command: parser.VoiceRealCommand, announce: Callable[[int], None]
) -> None:
    del command
    announce(18_000)


def _compose(exec_exit_code: int = 0) -> stack_fakes.FakeComposeRunner:
    return stack_fakes.FakeComposeRunner(
        ports=stack_fakes.default_ports("apollo-smoke"),
        exec_exit_code=exec_exit_code,
    )


def _stack_controller(
    compose: stack_fakes.FakeComposeRunner,
) -> stack_domain.StackController:
    controller, _, _, _ = stack_fakes.make_controller(compose)
    return controller


def _build_harness(
    *,
    exec_exit_code: int = 0,
    stdin_text: str = "",
) -> tuple[
    app.CliApp,
    stack_fakes.FakeComposeRunner,
    FakeLlmClient,
    list[str],
    io.StringIO,
    io.StringIO,
]:
    compose = _compose(exec_exit_code)
    llm_client = FakeLlmClient()
    resolved_urls: list[str] = []

    def llm_factory(base_url: str) -> llm_domain.FakeLlmClient:
        resolved_urls.append(base_url)
        return llm_client

    stdout = io.StringIO()
    stderr = io.StringIO()
    cli_app = app.CliApp(
        controllers=app.Controllers(
            stack=_stack_controller(compose),
            create_device=_no_device,
            create_mac=_no_mac,
            create_llm=llm_factory,
            create_voice=lambda _: FakeVoiceClient(),
            create_skydive=_no_skydive,
        ),
        voice_runners=app.VoiceRunners(_serve_no_calls, lambda _, __: 0),
        streams=app.Streams(io.StringIO(stdin_text), stdout, stderr),
    )
    return cli_app, compose, llm_client, resolved_urls, stdout, stderr


class TestCliApp:
    def test_should_emit_json_and_env_formats_for_stack_up(self) -> None:
        cli_app, _, _, _, stdout, _ = _build_harness()
        command = parser.parse_args(["stack", "up", "smoke"])

        exit_code = cli_app.execute(command)

        assert exit_code == 0
        assert json.loads(stdout.getvalue()) == {
            "task_id": "smoke",
            "project": "apollo-smoke",
            "relay_port": 32779,
            "fake_llm_port": 32778,
            "fake_voice_port": 32777,
            "relay_http_url": "http://127.0.0.1:32779",
            "relay_ws_url": "ws://127.0.0.1:32779",
            "fake_llm_url": "http://127.0.0.1:32778",
            "fake_voice_url": "http://127.0.0.1:32777",
            "android_adb_reverse": "adb reverse tcp:32779 tcp:32779",
        }

        cli_app_env, _, _, _, stdout_env, _ = _build_harness()
        env_cmd = parser.parse_args(["stack", "up", "smoke", "--format", "env"])

        assert cli_app_env.execute(env_cmd) == 0
        assert stdout_env.getvalue() == (
            "PROJECT=apollo-smoke\n"
            "RELAY_PORT=32779\n"
            "FAKE_LLM_PORT=32778\n"
            "FAKE_VOICE_PORT=32777\n"
            "RELAY_HTTP_URL=http://127.0.0.1:32779\n"
            "RELAY_WS_URL=ws://127.0.0.1:32779\n"
            "FAKE_LLM_URL=http://127.0.0.1:32778\n"
            "FAKE_VOICE_URL=http://127.0.0.1:32777\n"
            "ANDROID_ADB_REVERSE='adb reverse tcp:32779 tcp:32779'\n"
        )

    def test_should_emit_stack_info_json(self) -> None:
        cli_app, _, _, _, stdout, _ = _build_harness()

        exit_code = cli_app.execute(parser.parse_args(["stack", "info", "smoke"]))

        assert exit_code == 0
        assert json.loads(stdout.getvalue()) == {
            "endpoints": {
                "task_id": "smoke",
                "project": "apollo-smoke",
                "relay_port": 32779,
                "fake_llm_port": 32778,
                "fake_voice_port": 32777,
                "relay_http_url": "http://127.0.0.1:32779",
                "relay_ws_url": "ws://127.0.0.1:32779",
                "fake_llm_url": "http://127.0.0.1:32778",
                "fake_voice_url": "http://127.0.0.1:32777",
                "android_adb_reverse": "adb reverse tcp:32779 tcp:32779",
            },
            "services": [
                {
                    "service": service,
                    "name": f"apollo-smoke-{service}-1",
                    "state": "running",
                    "health": "healthy",
                }
                for service in ("relay", "hermes", "fake-llm", "fake-voice")
            ],
        }

    def test_should_emit_stack_health_json(self) -> None:
        cli_app, _, _, _, stdout, _ = _build_harness()

        exit_code = cli_app.execute(parser.parse_args(["stack", "health", "smoke"]))

        assert exit_code == 0
        assert json.loads(stdout.getvalue()) == {
            "task_id": "smoke",
            "project": "apollo-smoke",
            "relay": {"status": "ok", "service": "apollo-relay"},
            "llm": {"status": "ok", "model": "fake-gpt"},
            "voice": {"status": "ok"},
        }

    def test_should_emit_stack_down_json(self) -> None:
        cli_app, _, _, _, stdout, _ = _build_harness()

        exit_code = cli_app.execute(parser.parse_args(["stack", "down", "smoke"]))

        assert exit_code == 0
        assert json.loads(stdout.getvalue()) == {
            "task_id": "smoke",
            "project": "apollo-smoke",
            "status": "down",
        }

    def test_should_forward_hermes_flags_in_exec_hermes_with_or_without_separator(
        self,
    ) -> None:
        cli_app, compose, _, _, _, _ = _build_harness(exec_exit_code=3)
        cmd = parser.parse_args(
            ["stack", "exec-hermes", "smoke", "hermes", "chat", "-q", "Hello"],
        )

        assert cli_app.execute(cmd) == 3
        assert compose.calls == [
            ("exec_hermes", "apollo-smoke", ("hermes", "chat", "-q", "Hello")),
        ]

        sep_cmd = parser.parse_args(
            ["stack", "exec-hermes", "smoke", "--", "hermes", "gateway", "status"],
        )
        assert sep_cmd == parser.StackExecHermesCommand(
            compose_file=None,
            task_id="smoke",
            command=("hermes", "gateway", "status"),
        )

    def test_should_queue_reply_via_flags_resolving_task_url(self) -> None:
        cli_app, _, llm_client, resolved_urls, stdout, _ = _build_harness()
        cmd = parser.parse_args(
            [
                "llm",
                "queue",
                "smoke",
                "--content",
                "Hi from CLI",
                "--reasoning",
                "Step 1",
                "--tool-call",
                '{"id":"call_1","name":"lookup","arguments":{"k":1}}',
                "--chunk-size",
                "3",
            ],
        )

        exit_code = cli_app.execute(cmd)

        assert exit_code == 0
        assert resolved_urls == ["http://127.0.0.1:32778"]
        assert json.loads(stdout.getvalue()) == {"queued": 1}
        assert llm_client.queued_batches == [
            (
                llm_domain.ScriptedReply(
                    content="Hi from CLI",
                    reasoning_content="Step 1",
                    tool_calls=(
                        llm_domain.ToolCall(
                            id="call_1",
                            name="lookup",
                            arguments='{"k": 1}',
                        ),
                    ),
                    finish_reason="tool_calls",
                    status_code=200,
                    error_message="",
                    chunk_size=3,
                ),
            ),
        ]

    def test_should_queue_replies_from_stdin_and_file_using_explicit_url(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        payload = '{"replies": [{"content": "From stdin"}]}'
        cli_app, compose, llm_client, resolved_urls, stdout, _ = _build_harness(
            stdin_text=payload,
        )
        cmd = parser.parse_args(
            ["llm", "queue", "--url", "http://127.0.0.1:9000", "--file", "-"],
        )

        assert cli_app.execute(cmd) == 0
        assert compose.calls == []
        assert resolved_urls == ["http://127.0.0.1:9000"]
        assert json.loads(stdout.getvalue()) == {"queued": 1}
        assert llm_client.queued_batches == [
            (llm_domain.ScriptedReply(content="From stdin"),),
        ]

        queue_file = tmp_path / "replies.json"
        queue_file.write_text(
            '{"replies": [{"content": "From file"}]}',
            encoding="utf-8",
        )
        cli_app_file, _, llm_client_file, _, _, _ = _build_harness()
        file_cmd = parser.parse_args(
            [
                "llm",
                "queue",
                "--url",
                "http://127.0.0.1:9000",
                "--file",
                str(queue_file),
            ],
        )

        assert cli_app_file.execute(file_cmd) == 0
        assert llm_client_file.queued_batches == [
            (llm_domain.ScriptedReply(content="From file"),),
        ]

    def test_should_validate_queue_payload_before_resolving_stack_endpoints(
        self,
    ) -> None:
        cli_app, compose, llm_client, _, _, _ = _build_harness()
        cmd = parser.parse_args(
            ["llm", "queue", "smoke", "--json", '{"replies": [{"bad_key": 1}]}'],
        )

        with pytest.raises(fakes_domain.SchemaError):
            cli_app.execute(cmd)

        assert compose.calls == []
        assert llm_client.queued_batches == []

    def test_should_reject_missing_or_conflicting_llm_targets_and_flags(self) -> None:
        with pytest.raises(parser.UsageError):
            parser.parse_args(["llm", "health"])
        with pytest.raises(parser.UsageError):
            parser.parse_args(
                ["llm", "health", "smoke", "--url", "http://127.0.0.1:8000"]
            )

        cli_app, _, _, _, _, _ = _build_harness()
        mixed = parser.parse_args(
            [
                "llm",
                "queue",
                "smoke",
                "--json",
                '{"replies": [{"content": "a"}]}',
                "--content",
                "b",
            ],
        )
        with pytest.raises(parser.UsageError):
            cli_app.execute(mixed)

    def test_should_return_exit_code_2_on_cli_schema_error(self) -> None:
        stdout = io.StringIO()
        stderr = io.StringIO()

        code = app.run_cli(
            ["llm", "queue", "smoke", "--json", '{"replies": [{"typo": "x"}]}'],
            stdout=stdout,
            stderr=stderr,
        )

        assert code == 2
        assert stdout.getvalue() == ""
        assert "Invalid queue payload" in stderr.getvalue()


class TestVoiceCommands:
    def test_should_queue_a_script_from_flags_for_a_stack(self) -> None:
        output, client, urls = _run_voice(
            "queue", "smoke", "--hears", "First.", "--hears", "Second."
        )
        _run_voice("queue", "smoke", "--refuse", "used_up")

        assert output == {"queued": 1}
        assert client.queued == [{"hears": ["First.", "Second."]}]
        assert urls == ["http://127.0.0.1:32777"]

    def test_should_queue_scripts_from_stdin_for_a_standalone_fake(self) -> None:
        script = {"refuse": {"as": "used_up", "resets_at": 4_000_000_000}}

        _, client, urls = _run_voice(
            "queue",
            "--url",
            "http://127.0.0.1:9000",
            "--file",
            "-",
            stdin_text=json.dumps({"scripts": [script, {}]}),
        )

        assert client.queued == [script, {}]
        assert urls == ["http://127.0.0.1:9000"]

    @pytest.mark.parametrize(
        "arguments",
        [
            [],
            ["--json", '{"scripts": [{}]}', "--hears", "Both"],
            ["--json", '{"scripts": []}'],
            ["--json", '{"replies": [{}]}'],
            ["--json", "nonsense"],
        ],
    )
    def test_should_reject_a_queue_without_one_clear_source(
        self,
        arguments: list[str],
    ) -> None:
        with pytest.raises((parser.UsageError, fakes_domain.SchemaError)):
            _run_voice("queue", "smoke", *arguments)

    def test_should_set_the_allowance(self) -> None:
        output, client, _ = _run_voice(
            "allowance", "smoke", "--used-percent", "100", "--resets-at", "4000000000"
        )

        assert output == {"used_percent": 100, "resets_at": 4_000_000_000}
        assert client.allowances == [voice_domain.Allowance(100, 4_000_000_000)]

    @pytest.mark.parametrize(
        ("arguments", "check"),
        [
            ([], voice_domain.Check()),
            (["--told"], voice_domain.Check(is_told=True)),
            (
                ["--delay", "9.5", "--refuse", "used_up"],
                voice_domain.Check(delay_seconds=9.5, refuse_as="used_up"),
            ),
        ],
        ids=["not told", "told", "late failure"],
    )
    def test_should_queue_a_check(
        self, arguments: list[str], check: voice_domain.Check
    ) -> None:
        output, client, _ = _run_voice("check", "smoke", *arguments)

        assert output == {"queued": 1}
        assert client.queued_checks == [check]

    def test_should_list_the_checks(self) -> None:
        output, _, _ = _run_voice("checks", "smoke")

        assert output == {
            "checks": [{"model": "luna", "asked": "At 8:15.", "headers": {}}]
        }

    def test_should_list_calls_and_show_the_latest_in_full(self) -> None:
        summary = {
            "state": "ended",
            "ended_by": "client_request",
            "audio": {"seconds": 2.0, "speech_seconds": 1.5, "loudest_level": 0.25},
        }

        listed, _, _ = _run_voice("calls", "smoke")
        latest, _, _ = _run_voice("inspect", "smoke")

        assert listed == {
            "calls": [{"id": "rtc_1", **summary}, {"id": "rtc_2", **summary}]
        }
        assert latest == {
            "id": "rtc_2",
            **summary,
            "headers": {"authorization": False},
            "session": {"model": "gpt-live"},
            "received": [{"at": 1.5, "message": {"type": "session.close"}}],
            "sent": [],
        }

    def test_should_save_the_audio_of_the_chosen_call(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        target = tmp_path / "call.wav"

        output, _, _ = _run_voice(
            "audio", "smoke", "--call", "rtc_1", "--output", str(target)
        )

        assert output == {"call_id": "rtc_1", "output": str(target)}
        assert target.read_bytes() == b"RIFF rtc_1"

    def test_should_name_an_unknown_call(self) -> None:
        with pytest.raises(voice_domain.UnknownCallError, match="rtc_9"):
            _run_voice("inspect", "smoke", "--call", "rtc_9")


class TestSkydiveCommands:
    def test_should_queue_scripts_and_refusals_for_a_stack(self) -> None:
        script = {"steps": [{"do": "drop"}]}

        _, from_json, urls = _run_skydive(
            "queue", "smoke", "--json", json.dumps({"scripts": [script]})
        )
        output, refusing, _ = _run_skydive("queue", "smoke", "--refuse", "used_up")

        assert from_json.queued == [script]
        assert urls == ["http://127.0.0.1:32777"]
        assert refusing.queued == [{"refuse": {"as": "used_up"}}]
        assert output == {"queued": 1}

    def test_should_summarize_all_sessions_but_show_everything_of_the_latest(
        self,
    ) -> None:
        listed, _, _ = _run_skydive("sessions", "smoke")
        latest, _, _ = _run_skydive("inspect", "smoke")

        assert isinstance(listed, dict)
        assert isinstance(latest, dict)
        first, second = listed["sessions"]
        assert (first["id"], second["id"]) == ("rtc_1", "rtc_2")
        assert latest == {
            **second,
            "headers": {"authorization": False},
            "session": {"type": "skydive"},
            "received": [],
            "sent": [{"at": 0.5, "message": {"type": "session.created"}}],
        }

    def test_should_save_the_latest_picture_of_the_chosen_session(
        self, tmp_path: pathlib.Path
    ) -> None:
        target = tmp_path / "screen.png"

        _run_skydive("picture", "smoke", "--session", "rtc_1", "--output", str(target))

        assert target.read_bytes() == b"PNG rtc_1"

    @pytest.mark.parametrize(
        ("action", "output"),
        [("cue", {"session_id": "rtc_2"}), ("reset", {"status": "reset"})],
    )
    def test_should_control_the_running_session(
        self, action: str, output: object
    ) -> None:
        assert _run_skydive(action, "smoke")[0] == output

    def test_should_name_an_unknown_session(self) -> None:
        with pytest.raises(skydive_domain.UnknownSessionError, match="rtc_9"):
            _run_skydive("inspect", "smoke", "--session", "rtc_9")


class TestVoiceCasesCommand:
    @pytest.mark.parametrize(
        ("arguments", "source"),
        [
            (["smoke"], parser.ServiceTarget(task_id="smoke", url=None)),
            (
                ["--login-host", "my-hermes", "--max-used-percent", "40"],
                parser.RealVoiceSource(
                    real_voice_domain.LoginHost("my-hermes"),
                    real_voice_domain.Limits(
                        voice_cases_domain.MAX_CALL_SECONDS, max_used_percent=40
                    ),
                ),
            ),
            (
                ["--recordings", "calls"],
                parser.RecordingsSource(pathlib.Path("calls")),
            ),
        ],
    )
    def test_should_choose_where_the_calls_come_from(
        self,
        arguments: list[str],
        source: parser.ServiceTarget | parser.RealVoiceSource | parser.RecordingsSource,
    ) -> None:
        command = parser.parse_args(
            ["voice", "cases", *arguments, "--case", "nod", "--case", "two"]
        )

        assert command == parser.VoiceCasesCommand(
            compose_file=None,
            source=source,
            options=voice_cases_domain.Options(names=("nod", "two")),
        )

    def test_should_pass_on_everything_to_try(self) -> None:
        command = parser.parse_args(
            [
                "voice",
                "cases",
                "--url",
                "http://127.0.0.1:1",
                "--runs",
                "3",
                "--cases-file",
                "mine.json",
                "--instructions",
                "prompt.txt",
                "--model",
                "other",
                "--voice",
                "ember",
                "--speaker",
                "Daniel",
                "--output",
                "kept",
            ]
        )

        assert command == parser.VoiceCasesCommand(
            compose_file=None,
            source=parser.ServiceTarget(task_id=None, url="http://127.0.0.1:1"),
            options=voice_cases_domain.Options(
                runs=3,
                cases_file=pathlib.Path("mine.json"),
                instructions=pathlib.Path("prompt.txt"),
                model="other",
                voice="ember",
                speaker="Daniel",
                output=pathlib.Path("kept"),
            ),
        )

    @pytest.mark.parametrize(
        "arguments", [[], ["smoke", "--login-host", "h"], ["--url", "u", "smoke"]]
    )
    def test_should_ask_for_exactly_one_source(self, arguments: list[str]) -> None:
        with pytest.raises(parser.UsageError, match="exactly one"):
            parser.parse_args(["voice", "cases", *arguments])


class TestDeviceArguments:
    @pytest.mark.parametrize(
        ("arguments", "expected"),
        [
            (["up", "demo"], parser.DeviceUpCommand(None, "demo", None)),
            (
                ["up", "demo", "--android", "31"],
                parser.DeviceUpCommand(None, "demo", "31"),
            ),
            (
                ["install", "demo"],
                parser.DeviceInstallCommand(None, "demo", None, should_grant=True),
            ),
            (
                ["install", "demo", "other.apk", "--no-grant"],
                parser.DeviceInstallCommand(
                    None, "demo", pathlib.Path("other.apk"), should_grant=False
                ),
            ),
            (["pair", "demo"], parser.DevicePairCommand(None, "demo")),
            (
                ["tap", "demo", "New chat", "--nth", "2"],
                parser.DeviceTapCommand(None, "demo", "New chat", 2),
            ),
            (
                ["shot", "demo", "home.png"],
                parser.DeviceShotCommand(None, "demo", pathlib.Path("home.png")),
            ),
            (
                ["record", "demo", "scroll.mp4", "--seconds", "5"],
                parser.DeviceRecordCommand(None, "demo", pathlib.Path("scroll.mp4"), 5),
            ),
            (["down", "demo"], parser.DeviceDownCommand(None, "demo")),
        ],
    )
    def test_should_parse_device_commands(
        self, arguments: list[str], expected: parser.DeviceCommand
    ) -> None:
        assert parser.parse_args(["device", *arguments]) == expected

    @pytest.mark.parametrize(
        ("arguments", "expected"),
        [
            (
                ["draw", "demo", "after"],
                parser.PipDrawCommand(None, "demo", pathlib.Path("after")),
            ),
            (
                ["compare", "before", "after"],
                parser.PipCompareCommand(
                    None, pathlib.Path("before"), pathlib.Path("after"), 0
                ),
            ),
            (
                ["compare", "before", "after", "--tolerance", "3"],
                parser.PipCompareCommand(
                    None, pathlib.Path("before"), pathlib.Path("after"), 3
                ),
            ),
        ],
    )
    def test_should_parse_pip_commands(
        self, arguments: list[str], expected: parser.PipCommand
    ) -> None:
        assert parser.parse_args(["pip", *arguments]) == expected

    @pytest.mark.parametrize("version", ["34-ext8", "Baklava", "", "-1"])
    def test_should_refuse_an_android_version_that_is_no_api_level(
        self, version: str
    ) -> None:
        with pytest.raises(SystemExit) as raised:
            parser.parse_args(["device", "up", "demo", f"--android={version}"])

        assert raised.value.code == 2


class TestMacArguments:
    @pytest.mark.parametrize(
        ("arguments", "expected"),
        [
            (["up", "demo"], parser.MacUpCommand(None, "demo")),
            (
                ["install", "demo"],
                parser.MacInstallCommand(None, "demo", None, should_grant=True),
            ),
            (
                ["install", "demo", "out/Other.app", "--no-grant"],
                parser.MacInstallCommand(
                    None, "demo", pathlib.Path("out/Other.app"), should_grant=False
                ),
            ),
            (
                ["run", "demo"],
                parser.MacRunCommand(
                    None, "demo", mac_domain.AppStart("Apollo Dev.app", {}, ())
                ),
            ),
            (
                [
                    *("run", "demo", "--app", "Other.app", "--env", "URL=a=b c"),
                    *("--env", "EMPTY=", "--", "--first", "two words"),
                ],
                parser.MacRunCommand(
                    None,
                    "demo",
                    mac_domain.AppStart(
                        "Other.app",
                        {"URL": "a=b c", "EMPTY": ""},
                        ("--first", "two words"),
                    ),
                ),
            ),
            (
                ["shot", "demo", "home.png"],
                parser.MacShotCommand(None, "demo", pathlib.Path("home.png")),
            ),
            (
                ["record", "demo", "pip.mp4", "--seconds", "5"],
                parser.MacRecordCommand(None, "demo", pathlib.Path("pip.mp4"), 5),
            ),
            (
                ["press", "demo", "shift+alt+space"],
                parser.MacPressCommand(None, "demo", "shift+alt+space"),
            ),
            (
                ["click", "demo", "12", "340"],
                parser.MacClickCommand(
                    None,
                    "demo",
                    mac_domain.Click(mac_domain.Point(12, 340), "left", 1),
                ),
            ),
            (
                ["click", "demo", "12", "340", "--right", "--double"],
                parser.MacClickCommand(
                    None,
                    "demo",
                    mac_domain.Click(mac_domain.Point(12, 340), "right", 2),
                ),
            ),
            (
                ["drag", "demo", "1", "2", "3", "4", "--seconds", "1.5"],
                parser.MacDragCommand(
                    None,
                    "demo",
                    mac_domain.Drag(
                        mac_domain.Point(1, 2), mac_domain.Point(3, 4), 1.5
                    ),
                ),
            ),
            (
                ["pair", "demo"],
                parser.MacPairCommand(None, "demo", "Apollo Dev.app", "demo"),
            ),
            (
                ["pair", "demo", "--stack", "other"],
                parser.MacPairCommand(None, "demo", "Apollo Dev.app", "other"),
            ),
            (["sound", "demo"], parser.MacSoundCommand(None, "demo", None)),
            (
                ["sound", "demo", "talk.aiff"],
                parser.MacSoundCommand(None, "demo", pathlib.Path("talk.aiff")),
            ),
            (
                ["cost", "demo", "out", "--situation", "asleep", "--seconds", "20"],
                parser.MacCostCommand(
                    None,
                    "demo",
                    pathlib.Path("out"),
                    "Apollo Dev.app",
                    mac_cost.Options(20, (mac_cost.Situation.ASLEEP,)),
                ),
            ),
            (["windows", "demo"], parser.MacWindowsCommand(None, "demo")),
            (["down", "demo"], parser.MacDownCommand(None, "demo")),
        ],
    )
    def test_should_parse_mac_commands(
        self, arguments: list[str], expected: parser.MacCommand
    ) -> None:
        assert parser.parse_args(["mac", *arguments]) == expected

    @pytest.mark.parametrize(
        "arguments",
        [
            ["--env", "NO_VALUE"],
            ["--env", "=value"],
            ["--app", "build/Other.app"],
            ["--app", "Other"],
        ],
    )
    def test_should_refuse_to_run_with_unusable_options(
        self, arguments: list[str]
    ) -> None:
        with pytest.raises(SystemExit) as raised:
            parser.parse_args(["mac", "run", "demo", *arguments])

        assert raised.value.code == 2


class TestPipArguments:
    def test_should_measure_every_situation_in_its_usual_order_by_default(
        self,
    ) -> None:
        command = parser.parse_args(["pip", "cost", "demo", "pip.json"])

        assert command == parser.PipCostCommand(
            None,
            "demo",
            pathlib.Path("pip.json"),
            pip_cost_domain.Options(),
            release_apk=None,
            debug_apk=None,
            before_apk=None,
        )

    @pytest.mark.parametrize(
        "arguments",
        [
            ["--repeats", "2"],
            ["--seconds", "9"],
            ["--seconds", "61"],
            ["--hat", "Santa<"],
        ],
    )
    def test_should_refuse_what_it_could_not_measure(
        self, arguments: list[str]
    ) -> None:
        with pytest.raises(parser.UsageError):
            parser.parse_args(["pip", "cost", "demo", "pip.json", *arguments])
