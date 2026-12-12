from __future__ import annotations

import dataclasses
import json
import pathlib
import shlex
import sys
from collections.abc import Callable
from typing import TextIO

import httpx

from apollo_dev.cli import parser
from apollo_dev.llm import domain as llm_domain
from apollo_dev.llm import http_adapter as llm_http_adapter
from apollo_dev.llm import schemas as llm_schemas
from apollo_dev.stack import compose_adapter, relay_http_adapter
from apollo_dev.stack import domain as stack_domain

_DEFAULT_HTTP_TIMEOUT_SECONDS = 15.0
_EXIT_OK = 0
_EXIT_RUNTIME_ERROR = 1
_EXIT_VALIDATION_ERROR = 2

LlmControllerFactory = Callable[[str], llm_domain.LlmController]


def default_compose_file() -> pathlib.Path:
    return pathlib.Path(__file__).resolve().parents[3] / "docker-compose.yml"


def format_env_endpoints(endpoints: stack_domain.StackEndpoints) -> str:
    pairs = (
        ("PROJECT", endpoints.project),
        ("RELAY_PORT", str(endpoints.relay_port)),
        ("FAKE_LLM_PORT", str(endpoints.fake_llm_port)),
        ("RELAY_HTTP_URL", endpoints.relay_http_url),
        ("RELAY_WS_URL", endpoints.relay_ws_url),
        ("FAKE_LLM_URL", endpoints.fake_llm_url),
        ("ANDROID_ADB_REVERSE", endpoints.android_adb_reverse),
    )
    return "\n".join(f"{key}={shlex.quote(value)}" for key, value in pairs)


def _decode_tool_calls(raw_tool_calls: tuple[str, ...]) -> list[object]:
    decoded: list[object] = []
    for index, raw_item in enumerate(raw_tool_calls):
        try:
            decoded.append(json.loads(raw_item))
        except json.JSONDecodeError as error:
            msg = f"Invalid JSON for --tool-call #{index + 1}: {error.msg}"
            raise llm_domain.SchemaError(msg) from error
    return decoded


def _has_single_reply_flags(options: parser.LlmQueueOptions) -> bool:
    return any(
        (
            options.content is not None,
            options.reasoning is not None,
            bool(options.tool_calls),
            options.finish_reason is not None,
            options.status_code is not None,
            options.error_message is not None,
            options.chunk_size is not None,
            options.chunk_delay_ms is not None,
        ),
    )


def _read_queue_source(
    options: parser.LlmQueueOptions,
    stdin: TextIO,
) -> str:
    if options.raw_json is not None:
        return options.raw_json
    if options.file_path == "-":
        return stdin.read()
    if options.file_path is None:
        msg = "Missing queue payload source."
        raise parser.UsageError(msg)
    try:
        return pathlib.Path(options.file_path).read_text(encoding="utf-8")
    except OSError as error:
        msg = f"Failed to read queue file {options.file_path!r}: {error}"
        raise parser.UsageError(msg) from error


def _build_single_reply_fields(options: parser.LlmQueueOptions) -> dict[str, object]:
    fields: dict[str, object] = {}
    if options.content is not None:
        fields["content"] = options.content
    if options.reasoning is not None:
        fields["reasoning_content"] = options.reasoning
    if options.tool_calls:
        fields["tool_calls"] = _decode_tool_calls(options.tool_calls)
    if options.finish_reason is not None:
        fields["finish_reason"] = options.finish_reason
    if options.status_code is not None:
        fields["status_code"] = options.status_code
    if options.error_message is not None:
        fields["error_message"] = options.error_message
    if options.chunk_size is not None:
        fields["chunk_size"] = options.chunk_size
    if options.chunk_delay_ms is not None:
        fields["chunk_delay_ms"] = options.chunk_delay_ms
    return fields


def resolve_queue_replies(
    options: parser.LlmQueueOptions,
    stdin: TextIO,
) -> tuple[llm_domain.ScriptedReply, ...]:
    has_raw = options.raw_json is not None
    has_file = options.file_path is not None
    has_flags = _has_single_reply_flags(options)

    if has_raw and has_file:
        msg = "Specify only one of --json or --file."
        raise parser.UsageError(msg)

    if (has_raw or has_file) and has_flags:
        msg = "Cannot mix --json/--file with single-reply flags."
        raise parser.UsageError(msg)

    if has_raw or has_file:
        raw_payload = _read_queue_source(options, stdin)
        return llm_schemas.parse_queue_payload_json(raw_payload)

    if not has_flags:
        msg = (
            "Provide a reply via --content/--reasoning/--tool-call/--status-code, "
            "or a batch payload via --json or --file."
        )
        raise parser.UsageError(msg)

    fields = _build_single_reply_fields(options)
    return (llm_schemas.parse_reply_fields(fields),)


class CliApp:
    def __init__(
        self,
        stack_controller: stack_domain.StackController,
        llm_controller_factory: LlmControllerFactory,
        stdout: TextIO,
        stderr: TextIO,
        stdin: TextIO,
    ) -> None:
        self._stack = stack_controller
        self._llm_factory = llm_controller_factory
        self._stdout = stdout
        self._stderr = stderr
        self._stdin = stdin

    def execute(self, command: parser.ParsedCommand) -> int:
        if isinstance(
            command,
            (
                parser.StackUpCommand,
                parser.StackInfoCommand,
                parser.StackHealthCommand,
                parser.StackLogsCommand,
                parser.StackExecHermesCommand,
                parser.StackDownCommand,
            ),
        ):
            return self._execute_stack(command)
        return self._execute_llm(command)

    def _execute_stack(
        self,
        command: (
            parser.StackUpCommand
            | parser.StackInfoCommand
            | parser.StackHealthCommand
            | parser.StackLogsCommand
            | parser.StackExecHermesCommand
            | parser.StackDownCommand
        ),
    ) -> int:
        if isinstance(command, parser.StackUpCommand):
            return self._handle_stack_up(command)
        if isinstance(command, parser.StackInfoCommand):
            return self._handle_stack_info(command)
        if isinstance(command, parser.StackHealthCommand):
            return self._handle_stack_health(command)
        if isinstance(command, parser.StackLogsCommand):
            return self._stack.logs(command.task_id, command.service, command.tail)
        if isinstance(command, parser.StackExecHermesCommand):
            return self._stack.exec_hermes(command.task_id, command.command)
        result = self._stack.down(command.task_id)
        return self._write_json(dataclasses.asdict(result))

    def _execute_llm(
        self,
        command: (
            parser.LlmHealthCommand
            | parser.LlmModelsCommand
            | parser.LlmQueueCommand
            | parser.LlmRequestsCommand
            | parser.LlmResetCommand
        ),
    ) -> int:
        if isinstance(command, parser.LlmQueueCommand):
            replies = resolve_queue_replies(command.options, self._stdin)
            controller = self._resolve_llm_controller(command.target)
            result = controller.queue_replies(replies)
            return self._write_json(dataclasses.asdict(result))

        controller = self._resolve_llm_controller(command.target)
        if isinstance(command, parser.LlmHealthCommand):
            return self._write_json(dataclasses.asdict(controller.health()))
        if isinstance(command, parser.LlmModelsCommand):
            models = [dataclasses.asdict(item) for item in controller.models()]
            return self._write_json({"models": models})
        if isinstance(command, parser.LlmRequestsCommand):
            requests = [
                dataclasses.asdict(item) for item in controller.recorded_requests()
            ]
            return self._write_json({"requests": requests})
        return self._write_json(dataclasses.asdict(controller.reset()))

    def _handle_stack_up(self, command: parser.StackUpCommand) -> int:
        endpoints = self._stack.up(command.task_id)
        if command.output_format == "env":
            self._stdout.write(format_env_endpoints(endpoints) + "\n")
            return _EXIT_OK
        return self._write_json(dataclasses.asdict(endpoints))

    def _handle_stack_info(self, command: parser.StackInfoCommand) -> int:
        info = self._stack.info(command.task_id)
        if command.output_format == "env":
            self._stdout.write(format_env_endpoints(info.endpoints) + "\n")
            return _EXIT_OK
        return self._write_json(dataclasses.asdict(info))

    def _handle_stack_health(self, command: parser.StackHealthCommand) -> int:
        health = self._stack.health(command.task_id)
        return self._write_json(dataclasses.asdict(health))

    def _resolve_llm_controller(
        self,
        target: parser.LlmTarget,
    ) -> llm_domain.LlmController:
        if target.url is not None:
            return self._llm_factory(target.url)
        if target.task_id is None:
            msg = "Provide either <task-id> or --url."
            raise parser.UsageError(msg)
        endpoints = self._stack.resolve_endpoints(target.task_id)
        return self._llm_factory(endpoints.fake_llm_url)

    def _write_json(self, payload: object) -> int:
        self._stdout.write(json.dumps(payload, indent=2) + "\n")
        return _EXIT_OK


def run_cli(
    argv: list[str] | None = None,
    stdout: TextIO | None = None,
    stderr: TextIO | None = None,
    stdin: TextIO | None = None,
) -> int:
    out_stream = sys.stdout if stdout is None else stdout
    err_stream = sys.stderr if stderr is None else stderr
    in_stream = sys.stdin if stdin is None else stdin

    try:
        command = parser.parse_args(argv)
    except parser.UsageError as error:
        err_stream.write(f"error: {error}\n")
        return _EXIT_VALIDATION_ERROR

    compose_file = (
        default_compose_file() if command.compose_file is None else command.compose_file
    )

    with httpx.Client(timeout=_DEFAULT_HTTP_TIMEOUT_SECONDS) as http_client:
        compose = compose_adapter.DockerComposeAdapter(compose_file, stderr=err_stream)
        relay_health = relay_http_adapter.HttpRelayHealthChecker(http_client)
        llm_health = llm_http_adapter.HttpStackLlmHealthChecker(http_client)
        stack_controller = stack_domain.StackController(
            compose=compose,
            relay_health=relay_health,
            llm_health=llm_health,
        )

        def create_llm_controller(base_url: str) -> llm_domain.LlmController:
            client = llm_http_adapter.HttpFakeLlmClient(base_url, http_client)
            return llm_domain.LlmController(client)

        app = CliApp(
            stack_controller=stack_controller,
            llm_controller_factory=create_llm_controller,
            stdout=out_stream,
            stderr=err_stream,
            stdin=in_stream,
        )
        try:
            return app.execute(command)
        except (
            parser.UsageError,
            stack_domain.InvalidTaskIdError,
            stack_domain.InvalidArgumentError,
            llm_domain.SchemaError,
        ) as error:
            err_stream.write(f"error: {error}\n")
            return _EXIT_VALIDATION_ERROR
        except (
            stack_domain.CommandFailedError,
            stack_domain.EndpointResolutionError,
            stack_domain.HealthCheckError,
            llm_domain.TransportError,
        ) as error:
            err_stream.write(f"error: {error}\n")
            return _EXIT_RUNTIME_ERROR
