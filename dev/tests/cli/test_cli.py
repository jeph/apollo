from __future__ import annotations

import io
import json
import pathlib
from typing import TYPE_CHECKING

import pytest

from apollo_dev.cli import app, parser
from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.llm import domain as llm_domain
from apollo_dev.real_voice import domain as real_voice_domain
from apollo_dev.stack import domain as stack_domain
from apollo_dev.voice import domain as voice_domain
from apollo_dev.voice_cases import domain as voice_cases_domain

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping

    from apollo_dev.device import domain as device_domain


class FakeComposeRunner:
    def __init__(self, exec_exit_code: int = 0) -> None:
        self._exec_exit_code = exec_exit_code
        self.calls: list[tuple[object, ...]] = []

    def up(self, project: str, media_ports: range) -> None:
        self.calls.append(("up", project, media_ports))

    def media_ports(self, project: str) -> range | None:
        del project
        return range(40_120, 40_130)

    def down(self, project: str) -> None:
        self.calls.append(("down", project))

    def resolve_port(
        self,
        project: str,
        service: stack_domain.ServiceName,
        container_port: int,
    ) -> stack_domain.HostPort:
        self.calls.append(("resolve_port", project, service, container_port))
        if service == "relay":
            return stack_domain.HostPort(host="127.0.0.1", port=32779)
        port = 32778 if service == "fake-llm" else 32777
        return stack_domain.HostPort(host="127.0.0.1", port=port)

    def list_services(self, project: str) -> tuple[stack_domain.ServiceStatus, ...]:
        self.calls.append(("list_services", project))
        return tuple(
            stack_domain.ServiceStatus(
                service=service,
                name=f"{project}-{service}-1",
                state="running",
                health="healthy",
            )
            for service in ("relay", "fake-voice")
        )

    def logs(
        self,
        project: str,
        service: stack_domain.ServiceName | None,
        tail: int,
    ) -> int:
        self.calls.append(("logs", project, service, tail))
        return 0

    def exec_hermes(self, project: str, command: tuple[str, ...]) -> int:
        self.calls.append(("exec_hermes", project, command))
        return self._exec_exit_code

    def read_hermes(self, project: str, command: tuple[str, ...]) -> str:
        self.calls.append(("read_hermes", project, command))
        return ""


class FakeRelayHealthChecker:
    def check_health(self, relay_http_url: str) -> stack_domain.RelayHealth:
        del relay_http_url
        return stack_domain.RelayHealth(status="ok", service="apollo-relay")


class FakeStackLlmHealthChecker:
    def check_health(self, fake_llm_url: str) -> stack_domain.LlmHealthSummary:
        del fake_llm_url
        return stack_domain.LlmHealthSummary(status="ok", model="fake-gpt")


class FakeStackVoiceHealthChecker:
    def check_health(self, fake_voice_url: str) -> stack_domain.VoiceHealthSummary:
        del fake_voice_url
        return stack_domain.VoiceHealthSummary(status="ok")


class FakeMediaPortPicker:
    def pick(self, project: str) -> range:
        del project
        return range(40_120, 40_130)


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
        self.queued_looks: list[voice_domain.Look] = []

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

    def queue_look(self, look: voice_domain.Look) -> voice_domain.QueueResult:
        self.queued_looks.append(look)
        return voice_domain.QueueResult(queued=len(self.queued_looks))

    def looks(self) -> tuple[voice_domain.AskedLook, ...]:
        return (voice_domain.AskedLook("note", "luna", "Describe.", 9, {}),)

    def reset(self) -> voice_domain.ResetResult:
        return voice_domain.ResetResult(status="reset")

    def cue(self) -> voice_domain.CueResult:
        return voice_domain.CueResult(call_id="rtc_1")

    def calls(self) -> tuple[voice_domain.VoiceCall, ...]:
        return (voice_call("rtc_1"), voice_call("rtc_2"))

    def audio(self, call_id: str) -> bytes:
        return f"RIFF {call_id}".encode()


def _run_voice(
    *arguments: str,
    stdin_text: str = "",
) -> tuple[object, FakeVoiceClient, list[str]]:
    compose = FakeComposeRunner()
    client = FakeVoiceClient()
    urls: list[str] = []

    def voice_factory(base_url: str) -> voice_domain.VoiceController:
        urls.append(base_url)
        return voice_domain.VoiceController(client)

    stdout = io.StringIO()
    cli_app = app.CliApp(
        controllers=app.Controllers(
            stack=_stack_controller(compose),
            create_device=_no_device,
            create_llm=lambda _: llm_domain.LlmController(FakeLlmClient()),
            create_voice=voice_factory,
        ),
        voice_runners=app.VoiceRunners(_serve_no_calls, lambda _, __: 0),
        streams=app.Streams(io.StringIO(stdin_text), stdout, io.StringIO()),
    )
    assert cli_app.execute(parser.parse_args(["voice", *arguments])) == 0
    return json.loads(stdout.getvalue()), client, urls


def _no_device() -> device_domain.DeviceController:
    msg = "This test has no device."
    raise AssertionError(msg)


def _serve_no_calls(
    command: parser.VoiceRealCommand, announce: Callable[[int], None]
) -> None:
    del command
    announce(18_000)


def _stack_controller(compose: FakeComposeRunner) -> stack_domain.StackController:
    return stack_domain.StackController(
        compose=compose,
        relay_health=FakeRelayHealthChecker(),
        llm_health=FakeStackLlmHealthChecker(),
        voice_health=FakeStackVoiceHealthChecker(),
        media_ports=FakeMediaPortPicker(),
    )


def _build_harness(
    *,
    exec_exit_code: int = 0,
    stdin_text: str = "",
) -> tuple[
    app.CliApp,
    FakeComposeRunner,
    FakeLlmClient,
    list[str],
    io.StringIO,
    io.StringIO,
]:
    compose = FakeComposeRunner(exec_exit_code=exec_exit_code)
    llm_client = FakeLlmClient()
    resolved_urls: list[str] = []

    def llm_factory(base_url: str) -> llm_domain.LlmController:
        resolved_urls.append(base_url)
        return llm_domain.LlmController(llm_client)

    stdout = io.StringIO()
    stderr = io.StringIO()
    cli_app = app.CliApp(
        controllers=app.Controllers(
            stack=_stack_controller(compose),
            create_device=_no_device,
            create_llm=llm_factory,
            create_voice=lambda _: voice_domain.VoiceController(FakeVoiceClient()),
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
                for service in ("relay", "fake-voice")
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
        ("arguments", "look"),
        [
            (["--text", "At 14:31."], voice_domain.Look("question", "At 14:31.")),
            (
                ["--for", "note", "--text", "Settings.", "--order", "Tell Hermes"],
                voice_domain.Look("note", "Settings.", ("Tell Hermes",)),
            ),
            (
                ["--for", "telling", "--told"],
                voice_domain.Look("telling", is_told=True),
            ),
            (
                ["--delay", "9.5", "--refuse", "used_up"],
                voice_domain.Look("question", delay_seconds=9.5, refuse_as="used_up"),
            ),
        ],
        ids=["answer", "note with an order", "telling", "late failure"],
    )
    def test_should_queue_a_look_at_the_screen(
        self, arguments: list[str], look: voice_domain.Look
    ) -> None:
        output, client, _ = _run_voice("look", "smoke", *arguments)

        assert output == {"queued": 1}
        assert client.queued_looks == [look]

    def test_should_list_the_looks_at_the_screen(self) -> None:
        output, _, _ = _run_voice("looks", "smoke")

        assert output == {
            "looks": [
                {
                    "kind": "note",
                    "model": "luna",
                    "asked": "Describe.",
                    "picture_bytes": 9,
                    "headers": {},
                }
            ]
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

    @pytest.mark.parametrize("version", ["34-ext8", "Baklava", "", "-1"])
    def test_should_refuse_an_android_version_that_is_no_api_level(
        self, version: str
    ) -> None:
        with pytest.raises(SystemExit) as raised:
            parser.parse_args(["device", "up", "demo", f"--android={version}"])

        assert raised.value.code == 2
