from __future__ import annotations

import io
import json
from typing import TYPE_CHECKING

import pytest

from apollo_dev.cli import app, parser
from apollo_dev.llm import domain as llm_domain
from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    import pathlib


class FakeComposeRunner:
    def __init__(self, exec_exit_code: int = 0) -> None:
        self._exec_exit_code = exec_exit_code
        self.calls: list[tuple[object, ...]] = []

    def up(self, project: str) -> None:
        self.calls.append(("up", project))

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
        return stack_domain.HostPort(host="127.0.0.1", port=32778)

    def list_services(self, project: str) -> tuple[stack_domain.ServiceStatus, ...]:
        self.calls.append(("list_services", project))
        return (
            stack_domain.ServiceStatus(
                service="relay",
                name=f"{project}-relay-1",
                state="running",
                health="healthy",
            ),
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


class FakeRelayHealthChecker:
    def check_health(self, relay_http_url: str) -> stack_domain.RelayHealth:
        del relay_http_url
        return stack_domain.RelayHealth(status="ok", service="apollo-relay")


class FakeStackLlmHealthChecker:
    def check_health(self, fake_llm_url: str) -> stack_domain.LlmHealthSummary:
        del fake_llm_url
        return stack_domain.LlmHealthSummary(status="ok", model="fake-gpt")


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
    stack_controller = stack_domain.StackController(
        compose=compose,
        relay_health=FakeRelayHealthChecker(),
        llm_health=FakeStackLlmHealthChecker(),
    )
    llm_client = FakeLlmClient()
    resolved_urls: list[str] = []

    def llm_factory(base_url: str) -> llm_domain.LlmController:
        resolved_urls.append(base_url)
        return llm_domain.LlmController(llm_client)

    stdout = io.StringIO()
    stderr = io.StringIO()
    cli_app = app.CliApp(
        stack_controller=stack_controller,
        llm_controller_factory=llm_factory,
        stdout=stdout,
        stderr=stderr,
        stdin=io.StringIO(stdin_text),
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
            "relay_http_url": "http://127.0.0.1:32779",
            "relay_ws_url": "ws://127.0.0.1:32779",
            "fake_llm_url": "http://127.0.0.1:32778",
            "android_adb_reverse": "adb reverse tcp:32779 tcp:32779",
        }

        cli_app_env, _, _, _, stdout_env, _ = _build_harness()
        env_cmd = parser.parse_args(["stack", "up", "smoke", "--format", "env"])

        assert cli_app_env.execute(env_cmd) == 0
        assert stdout_env.getvalue() == (
            "PROJECT=apollo-smoke\n"
            "RELAY_PORT=32779\n"
            "FAKE_LLM_PORT=32778\n"
            "RELAY_HTTP_URL=http://127.0.0.1:32779\n"
            "RELAY_WS_URL=ws://127.0.0.1:32779\n"
            "FAKE_LLM_URL=http://127.0.0.1:32778\n"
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
                "relay_http_url": "http://127.0.0.1:32779",
                "relay_ws_url": "ws://127.0.0.1:32779",
                "fake_llm_url": "http://127.0.0.1:32778",
                "android_adb_reverse": "adb reverse tcp:32779 tcp:32779",
            },
            "services": [
                {
                    "service": "relay",
                    "name": "apollo-smoke-relay-1",
                    "state": "running",
                    "health": "healthy",
                },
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

        with pytest.raises(llm_domain.SchemaError):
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
