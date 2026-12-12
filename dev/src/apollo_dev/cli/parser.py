from __future__ import annotations

import argparse
import dataclasses
import pathlib
from typing import TYPE_CHECKING, Literal

from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    from collections.abc import Sequence

OutputFormat = Literal["json", "env"]


class UsageError(ValueError):
    pass


@dataclasses.dataclass(frozen=True)
class LlmTarget:
    task_id: str | None
    url: str | None


@dataclasses.dataclass(frozen=True)
class StackUpCommand:
    compose_file: pathlib.Path | None
    task_id: str
    output_format: OutputFormat


@dataclasses.dataclass(frozen=True)
class StackInfoCommand:
    compose_file: pathlib.Path | None
    task_id: str
    output_format: OutputFormat


@dataclasses.dataclass(frozen=True)
class StackHealthCommand:
    compose_file: pathlib.Path | None
    task_id: str


@dataclasses.dataclass(frozen=True)
class StackLogsCommand:
    compose_file: pathlib.Path | None
    task_id: str
    service: stack_domain.ServiceName | None
    tail: int


@dataclasses.dataclass(frozen=True)
class StackExecHermesCommand:
    compose_file: pathlib.Path | None
    task_id: str
    command: tuple[str, ...]


@dataclasses.dataclass(frozen=True)
class StackDownCommand:
    compose_file: pathlib.Path | None
    task_id: str


@dataclasses.dataclass(frozen=True)
class LlmHealthCommand:
    compose_file: pathlib.Path | None
    target: LlmTarget


@dataclasses.dataclass(frozen=True)
class LlmModelsCommand:
    compose_file: pathlib.Path | None
    target: LlmTarget


@dataclasses.dataclass(frozen=True)
class LlmQueueOptions:
    raw_json: str | None = None
    file_path: str | None = None
    content: str | None = None
    reasoning: str | None = None
    tool_calls: tuple[str, ...] = ()
    finish_reason: str | None = None
    status_code: int | None = None
    error_message: str | None = None
    chunk_size: int | None = None
    chunk_delay_ms: int | None = None


@dataclasses.dataclass(frozen=True)
class LlmQueueCommand:
    compose_file: pathlib.Path | None
    target: LlmTarget
    options: LlmQueueOptions


@dataclasses.dataclass(frozen=True)
class LlmRequestsCommand:
    compose_file: pathlib.Path | None
    target: LlmTarget


@dataclasses.dataclass(frozen=True)
class LlmResetCommand:
    compose_file: pathlib.Path | None
    target: LlmTarget


ParsedCommand = (
    StackUpCommand
    | StackInfoCommand
    | StackHealthCommand
    | StackLogsCommand
    | StackExecHermesCommand
    | StackDownCommand
    | LlmHealthCommand
    | LlmModelsCommand
    | LlmQueueCommand
    | LlmRequestsCommand
    | LlmResetCommand
)


def _add_llm_target_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument(
        "task_id",
        nargs="?",
        default=None,
        help="Task ID of a running dev stack (resolves fake-llm URL via Docker).",
    )
    parser.add_argument(
        "--url",
        default=None,
        help="Explicit fake-llm base URL (for standalone instances).",
    )


def _build_stack_subcommands(
    subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
) -> None:
    stack_parser = subparsers.add_parser(
        "stack",
        help="Manage isolated per-task Docker test stacks.",
    )
    stack_sub = stack_parser.add_subparsers(dest="stack_action", required=True)

    up_parser = stack_sub.add_parser(
        "up",
        help="Build and start a task-isolated stack.",
    )
    up_parser.add_argument("task_id")
    up_parser.add_argument("--format", choices=("json", "env"), default="json")

    info_parser = stack_sub.add_parser(
        "info",
        help="Show stack endpoints and container status.",
    )
    info_parser.add_argument("task_id")
    info_parser.add_argument("--format", choices=("json", "env"), default="json")

    health_parser = stack_sub.add_parser(
        "health",
        help="Verify relay and fake-llm /health endpoints.",
    )
    health_parser.add_argument("task_id")

    logs_parser = stack_sub.add_parser("logs", help="Show Docker Compose logs.")
    logs_parser.add_argument("task_id")
    logs_parser.add_argument(
        "service",
        nargs="?",
        choices=stack_domain.VALID_SERVICES,
        default=None,
    )
    logs_parser.add_argument("--tail", type=int, default=200)

    exec_parser = stack_sub.add_parser(
        "exec-hermes",
        help="Execute a command inside the Hermes container as the hermes user.",
    )
    exec_parser.add_argument("task_id")
    exec_parser.add_argument("command", nargs=argparse.REMAINDER)

    down_parser = stack_sub.add_parser(
        "down",
        help="Stop and remove stack containers, volumes, network, and local images.",
    )
    down_parser.add_argument("task_id")


def _build_llm_subcommands(
    subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
) -> None:
    llm_parser = subparsers.add_parser(
        "llm",
        help="Control and inspect fake-llm with strict schema validation.",
    )
    llm_sub = llm_parser.add_subparsers(dest="llm_action", required=True)

    health_parser = llm_sub.add_parser("health", help="Check fake-llm /health.")
    _add_llm_target_args(health_parser)

    models_parser = llm_sub.add_parser("models", help="List fake-llm /v1/models.")
    _add_llm_target_args(models_parser)

    queue_parser = llm_sub.add_parser(
        "queue",
        help="Queue one or more schema-validated scripted replies.",
    )
    _add_llm_target_args(queue_parser)
    queue_parser.add_argument(
        "--json",
        dest="raw_json",
        default=None,
        help='Raw JSON queue payload matching {"replies": [...]}.',
    )
    queue_parser.add_argument(
        "--file",
        dest="file_path",
        default=None,
        help="Path to JSON file matching {'replies': [...]} (or '-' for stdin).",
    )
    queue_parser.add_argument("--content", default=None)
    queue_parser.add_argument("--reasoning", default=None)
    queue_parser.add_argument(
        "--tool-call",
        dest="tool_calls",
        action="append",
        default=[],
        help='Tool call JSON object: {"id": "...", "name": "...", "arguments": {...}}.',
    )
    queue_parser.add_argument("--finish-reason", default=None)
    queue_parser.add_argument("--status-code", type=int, default=None)
    queue_parser.add_argument("--error-message", default=None)
    queue_parser.add_argument("--chunk-size", type=int, default=None)
    queue_parser.add_argument("--chunk-delay-ms", type=int, default=None)

    requests_parser = llm_sub.add_parser(
        "requests",
        help="Inspect recorded /v1/chat/completions requests.",
    )
    _add_llm_target_args(requests_parser)

    reset_parser = llm_sub.add_parser(
        "reset",
        help="Clear queued replies and recorded requests.",
    )
    _add_llm_target_args(reset_parser)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="apollo-dev",
        description="Control Apollo's isolated local Docker test stack and fake-llm.",
    )
    parser.add_argument(
        "--compose-file",
        type=pathlib.Path,
        default=None,
        help="Override path to docker-compose.yml.",
    )
    subparsers = parser.add_subparsers(dest="group", required=True)
    _build_stack_subcommands(subparsers)
    _build_llm_subcommands(subparsers)
    return parser


def _parse_output_format(raw: str) -> OutputFormat:
    if raw == "env":
        return "env"
    if raw == "json":
        return "json"
    msg = f"Unsupported output format: {raw!r}."
    raise UsageError(msg)


def _parse_service_name(raw: str | None) -> stack_domain.ServiceName | None:
    if raw is None:
        return None
    if raw == "relay":
        return "relay"
    if raw == "hermes":
        return "hermes"
    if raw == "fake-llm":
        return "fake-llm"
    msg = f"Unsupported service name: {raw!r}."
    raise UsageError(msg)


def _require_str(namespace: argparse.Namespace, attr: str) -> str:
    value: object = getattr(namespace, attr, None)
    if not isinstance(value, str):
        msg = f"Expected string value for CLI argument {attr!r}."
        raise UsageError(msg)
    return value


def _optional_str(namespace: argparse.Namespace, attr: str) -> str | None:
    value: object = getattr(namespace, attr, None)
    if value is None:
        return None
    if not isinstance(value, str):
        msg = f"Expected string value for CLI argument {attr!r}."
        raise UsageError(msg)
    return value


def _optional_int(namespace: argparse.Namespace, attr: str) -> int | None:
    value: object = getattr(namespace, attr, None)
    if value is None:
        return None
    if isinstance(value, bool) or not isinstance(value, int):
        msg = f"Expected integer value for CLI argument {attr!r}."
        raise UsageError(msg)
    return value


def _optional_path(namespace: argparse.Namespace, attr: str) -> pathlib.Path | None:
    value: object = getattr(namespace, attr, None)
    if value is None:
        return None
    if not isinstance(value, pathlib.Path):
        msg = f"Expected path value for CLI argument {attr!r}."
        raise UsageError(msg)
    return value


def _string_list(namespace: argparse.Namespace, attr: str) -> list[str]:
    value: object = getattr(namespace, attr, None)
    if not isinstance(value, list) or not all(isinstance(item, str) for item in value):
        msg = f"Expected string list for CLI argument {attr!r}."
        raise UsageError(msg)
    return list(value)


def _extract_llm_target(namespace: argparse.Namespace) -> LlmTarget:
    task_id = _optional_str(namespace, "task_id")
    url = _optional_str(namespace, "url")
    if task_id is None and url is None:
        msg = "Provide either <task-id> or --url."
        raise UsageError(msg)
    if task_id is not None and url is not None:
        msg = "Provide either <task-id> or --url, not both."
        raise UsageError(msg)
    return LlmTarget(task_id=task_id, url=url)


def _parse_stack_command(
    namespace: argparse.Namespace,
    compose_file: pathlib.Path | None,
) -> ParsedCommand:
    action = _require_str(namespace, "stack_action")
    task_id = _require_str(namespace, "task_id")

    if action == "up":
        return StackUpCommand(
            compose_file=compose_file,
            task_id=task_id,
            output_format=_parse_output_format(_require_str(namespace, "format")),
        )
    if action == "info":
        return StackInfoCommand(
            compose_file=compose_file,
            task_id=task_id,
            output_format=_parse_output_format(_require_str(namespace, "format")),
        )
    if action == "health":
        return StackHealthCommand(compose_file=compose_file, task_id=task_id)
    if action == "logs":
        tail = _optional_int(namespace, "tail")
        return StackLogsCommand(
            compose_file=compose_file,
            task_id=task_id,
            service=_parse_service_name(_optional_str(namespace, "service")),
            tail=200 if tail is None else tail,
        )
    if action == "exec-hermes":
        raw_command = _string_list(namespace, "command")
        if raw_command and raw_command[0] == "--":
            raw_command = raw_command[1:]
        return StackExecHermesCommand(
            compose_file=compose_file,
            task_id=task_id,
            command=tuple(raw_command),
        )
    if action == "down":
        return StackDownCommand(compose_file=compose_file, task_id=task_id)
    msg = f"Unknown stack action: {action!r}."
    raise UsageError(msg)


def _parse_llm_command(
    namespace: argparse.Namespace,
    compose_file: pathlib.Path | None,
) -> ParsedCommand:
    action = _require_str(namespace, "llm_action")
    target = _extract_llm_target(namespace)

    if action == "health":
        return LlmHealthCommand(compose_file=compose_file, target=target)
    if action == "models":
        return LlmModelsCommand(compose_file=compose_file, target=target)
    if action == "queue":
        return LlmQueueCommand(
            compose_file=compose_file,
            target=target,
            options=LlmQueueOptions(
                raw_json=_optional_str(namespace, "raw_json"),
                file_path=_optional_str(namespace, "file_path"),
                content=_optional_str(namespace, "content"),
                reasoning=_optional_str(namespace, "reasoning"),
                tool_calls=tuple(_string_list(namespace, "tool_calls")),
                finish_reason=_optional_str(namespace, "finish_reason"),
                status_code=_optional_int(namespace, "status_code"),
                error_message=_optional_str(namespace, "error_message"),
                chunk_size=_optional_int(namespace, "chunk_size"),
                chunk_delay_ms=_optional_int(namespace, "chunk_delay_ms"),
            ),
        )
    if action == "requests":
        return LlmRequestsCommand(compose_file=compose_file, target=target)
    if action == "reset":
        return LlmResetCommand(compose_file=compose_file, target=target)
    msg = f"Unknown llm action: {action!r}."
    raise UsageError(msg)


def parse_args(argv: Sequence[str] | None = None) -> ParsedCommand:
    parser = build_parser()
    namespace = parser.parse_args(argv)
    compose_file = _optional_path(namespace, "compose_file")
    group = _require_str(namespace, "group")
    if group == "stack":
        return _parse_stack_command(namespace, compose_file)
    if group == "llm":
        return _parse_llm_command(namespace, compose_file)
    msg = f"Unknown command group: {group!r}."
    raise UsageError(msg)
