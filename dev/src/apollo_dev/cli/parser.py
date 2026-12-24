from __future__ import annotations

import argparse
import dataclasses
import pathlib
from typing import TYPE_CHECKING, Literal

from apollo_dev.real_voice import domain as real_voice_domain
from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    from collections.abc import Sequence

_ALL_PERCENT = 100

OutputFormat = Literal["json", "env"]


class UsageError(ValueError):
    pass


@dataclasses.dataclass(frozen=True)
class ServiceTarget:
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
    target: ServiceTarget


@dataclasses.dataclass(frozen=True)
class LlmModelsCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget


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
    target: ServiceTarget
    options: LlmQueueOptions


@dataclasses.dataclass(frozen=True)
class LlmRequestsCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget


@dataclasses.dataclass(frozen=True)
class LlmResetCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget


@dataclasses.dataclass(frozen=True)
class VoiceHealthCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget


@dataclasses.dataclass(frozen=True)
class VoiceQueueOptions:
    raw_json: str | None = None
    file_path: str | None = None
    hears: tuple[str, ...] = ()
    refuse: str | None = None


@dataclasses.dataclass(frozen=True)
class VoiceQueueCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget
    options: VoiceQueueOptions


@dataclasses.dataclass(frozen=True)
class VoiceAllowanceCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget
    used_percent: int
    resets_at: int | None


@dataclasses.dataclass(frozen=True)
class VoiceResetCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget


@dataclasses.dataclass(frozen=True)
class VoiceCallsCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget


@dataclasses.dataclass(frozen=True)
class VoiceInspectCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget
    call_id: str | None


@dataclasses.dataclass(frozen=True)
class VoiceAudioCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget
    call_id: str | None
    output: pathlib.Path


@dataclasses.dataclass(frozen=True)
class VoiceRealCommand:
    compose_file: pathlib.Path | None
    login_host: real_voice_domain.LoginHost
    limits: real_voice_domain.Limits
    port: int


StackCommand = (
    StackUpCommand
    | StackInfoCommand
    | StackHealthCommand
    | StackLogsCommand
    | StackExecHermesCommand
    | StackDownCommand
)
LlmCommand = (
    LlmHealthCommand
    | LlmModelsCommand
    | LlmQueueCommand
    | LlmRequestsCommand
    | LlmResetCommand
)
VoiceCommand = (
    VoiceHealthCommand
    | VoiceQueueCommand
    | VoiceAllowanceCommand
    | VoiceResetCommand
    | VoiceCallsCommand
    | VoiceInspectCommand
    | VoiceAudioCommand
)
ParsedCommand = StackCommand | LlmCommand | VoiceCommand | VoiceRealCommand

_TARGET_ONLY_VOICE_COMMANDS = {
    "health": VoiceHealthCommand,
    "reset": VoiceResetCommand,
    "calls": VoiceCallsCommand,
}


def _add_target_args(parser: argparse.ArgumentParser, service: str) -> None:
    parser.add_argument(
        "task_id",
        nargs="?",
        default=None,
        help=f"Task ID of a running dev stack (resolves {service} URL via Docker).",
    )
    parser.add_argument(
        "--url",
        default=None,
        help=f"Explicit {service} base URL (for standalone instances).",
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
        help="Verify relay, fake-llm and fake-voice /health endpoints.",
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
    logs_parser.add_argument("--tail", type=int, default=stack_domain.DEFAULT_LOG_TAIL)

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
    _add_target_args(health_parser, "fake-llm")

    models_parser = llm_sub.add_parser("models", help="List fake-llm /v1/models.")
    _add_target_args(models_parser, "fake-llm")

    queue_parser = llm_sub.add_parser(
        "queue",
        help="Queue one or more schema-validated scripted replies.",
    )
    _add_target_args(queue_parser, "fake-llm")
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
    _add_target_args(requests_parser, "fake-llm")

    reset_parser = llm_sub.add_parser(
        "reset",
        help="Clear queued replies and recorded requests.",
    )
    _add_target_args(reset_parser, "fake-llm")


def _build_voice_subcommands(
    subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
) -> None:
    voice_parser = subparsers.add_parser(
        "voice",
        help="Script and inspect the calls of fake-voice, or start real ones.",
    )
    voice_sub = voice_parser.add_subparsers(dest="voice_action", required=True)

    def add_action(name: str, summary: str) -> argparse.ArgumentParser:
        action_parser = voice_sub.add_parser(name, help=summary)
        _add_target_args(action_parser, "fake-voice")
        return action_parser

    add_action("health", "Check fake-voice /health.")

    queue_parser = add_action("queue", "Queue one script per call.")
    queue_parser.add_argument(
        "--json",
        dest="raw_json",
        default=None,
        help='Raw JSON matching {"scripts": [...]}.',
    )
    queue_parser.add_argument(
        "--file",
        dest="file_path",
        default=None,
        help="Path to a JSON file matching {'scripts': [...]} (or '-' for stdin).",
    )
    queue_parser.add_argument(
        "--hears",
        action="append",
        default=[],
        help="What the voice understands and hands over. Repeat for later requests.",
    )
    queue_parser.add_argument(
        "--refuse",
        default=None,
        help="Refuse the next call as 'used_up' or 'not_signed_in'.",
    )

    allowance_parser = add_action("allowance", "Set how much voice time is used up.")
    allowance_parser.add_argument("--used-percent", type=int, required=True)
    allowance_parser.add_argument(
        "--resets-at",
        type=int,
        default=None,
        help="Unix time in seconds (default: in two days).",
    )

    add_action("reset", "Hang up and forget scripts, calls and the allowance.")
    add_action("calls", "List the calls.")

    inspect_parser = add_action("inspect", "Show everything about one call.")
    audio_parser = add_action("audio", "Save the audio one call received as WAV.")
    for call_parser in (inspect_parser, audio_parser):
        call_parser.add_argument(
            "--call",
            dest="call_id",
            default=None,
            help="Call ID from 'voice calls' (default: the latest call).",
        )
    audio_parser.add_argument("--output", type=pathlib.Path, required=True)
    _add_real_voice_args(
        voice_sub.add_parser(
            "real",
            help="Start calls with OpenAI's real voice, using a ChatGPT login.",
        )
    )


def _add_real_voice_args(real_parser: argparse.ArgumentParser) -> None:
    real_parser.add_argument(
        "--login-host",
        required=True,
        help="SSH host with a Hermes that is signed in to ChatGPT.",
    )
    real_parser.add_argument(
        "--login-path",
        default=real_voice_domain.DEFAULT_LOGIN_PATH,
        help="Where that Hermes keeps its login (default: %(default)s).",
    )
    real_parser.add_argument(
        "--port",
        type=int,
        default=0,
        help="Port on 127.0.0.1 (default: a free one).",
    )
    real_parser.add_argument(
        "--max-seconds",
        type=_positive_int,
        default=real_voice_domain.DEFAULT_MAX_SECONDS,
        help="Hang up after this time (default: %(default)s).",
    )
    real_parser.add_argument(
        "--max-used-percent",
        type=_percent,
        default=real_voice_domain.DEFAULT_MAX_USED_PERCENT,
        help="Refuse calls once this much of the allowance is used "
        "(default: %(default)s).",
    )


def _positive_int(raw: str) -> int:
    value = int(raw)
    if value < 1:
        msg = f"{raw} is not above 0"
        raise argparse.ArgumentTypeError(msg)
    return value


def _percent(raw: str) -> int:
    value = _positive_int(raw)
    if value > _ALL_PERCENT:
        msg = f"{raw} is above {_ALL_PERCENT}"
        raise argparse.ArgumentTypeError(msg)
    return value


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="apollo-dev",
        description="Control Apollo's local Docker stack, fake-llm and fake-voice.",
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
    _build_voice_subcommands(subparsers)
    return parser


def _extract_target(namespace: argparse.Namespace) -> ServiceTarget:
    task_id = namespace.task_id
    url = namespace.url
    if task_id is None and url is None:
        msg = "Provide either <task-id> or --url."
        raise UsageError(msg)
    if task_id is not None and url is not None:
        msg = "Provide either <task-id> or --url, not both."
        raise UsageError(msg)
    return ServiceTarget(task_id=task_id, url=url)


def _parse_stack_command(namespace: argparse.Namespace) -> StackCommand:
    action = namespace.stack_action
    compose_file = namespace.compose_file
    task_id = namespace.task_id

    if action == "up":
        return StackUpCommand(
            compose_file=compose_file,
            task_id=task_id,
            output_format=namespace.format,
        )
    if action == "info":
        return StackInfoCommand(
            compose_file=compose_file,
            task_id=task_id,
            output_format=namespace.format,
        )
    if action == "health":
        return StackHealthCommand(compose_file=compose_file, task_id=task_id)
    if action == "logs":
        return StackLogsCommand(
            compose_file=compose_file,
            task_id=task_id,
            service=namespace.service,
            tail=namespace.tail,
        )
    if action == "exec-hermes":
        raw_command = namespace.command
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


def _parse_llm_command(namespace: argparse.Namespace) -> LlmCommand:
    action = namespace.llm_action
    compose_file = namespace.compose_file
    target = _extract_target(namespace)

    if action == "health":
        return LlmHealthCommand(compose_file=compose_file, target=target)
    if action == "models":
        return LlmModelsCommand(compose_file=compose_file, target=target)
    if action == "queue":
        return LlmQueueCommand(
            compose_file=compose_file,
            target=target,
            options=LlmQueueOptions(
                raw_json=namespace.raw_json,
                file_path=namespace.file_path,
                content=namespace.content,
                reasoning=namespace.reasoning,
                tool_calls=tuple(namespace.tool_calls),
                finish_reason=namespace.finish_reason,
                status_code=namespace.status_code,
                error_message=namespace.error_message,
                chunk_size=namespace.chunk_size,
                chunk_delay_ms=namespace.chunk_delay_ms,
            ),
        )
    if action == "requests":
        return LlmRequestsCommand(compose_file=compose_file, target=target)
    if action == "reset":
        return LlmResetCommand(compose_file=compose_file, target=target)
    msg = f"Unknown llm action: {action!r}."
    raise UsageError(msg)


def _parse_voice_command(namespace: argparse.Namespace) -> VoiceCommand:
    action = namespace.voice_action
    compose_file = namespace.compose_file
    target = _extract_target(namespace)

    if action in _TARGET_ONLY_VOICE_COMMANDS:
        command = _TARGET_ONLY_VOICE_COMMANDS[action]
        return command(compose_file=compose_file, target=target)
    if action == "queue":
        return VoiceQueueCommand(
            compose_file=compose_file,
            target=target,
            options=VoiceQueueOptions(
                raw_json=namespace.raw_json,
                file_path=namespace.file_path,
                hears=tuple(namespace.hears),
                refuse=namespace.refuse,
            ),
        )
    if action == "allowance":
        return VoiceAllowanceCommand(
            compose_file=compose_file,
            target=target,
            used_percent=namespace.used_percent,
            resets_at=namespace.resets_at,
        )
    if action == "inspect":
        return VoiceInspectCommand(
            compose_file=compose_file,
            target=target,
            call_id=namespace.call_id,
        )
    if action == "audio":
        return VoiceAudioCommand(
            compose_file=compose_file,
            target=target,
            call_id=namespace.call_id,
            output=namespace.output,
        )
    msg = f"Unknown voice action: {action!r}."
    raise UsageError(msg)


def _parse_real_voice_command(namespace: argparse.Namespace) -> VoiceRealCommand:
    return VoiceRealCommand(
        compose_file=namespace.compose_file,
        login_host=real_voice_domain.LoginHost(
            namespace.login_host, namespace.login_path
        ),
        limits=real_voice_domain.Limits(
            namespace.max_seconds, namespace.max_used_percent
        ),
        port=namespace.port,
    )


def parse_args(argv: Sequence[str] | None = None) -> ParsedCommand:
    namespace = build_parser().parse_args(argv)
    if namespace.group == "stack":
        return _parse_stack_command(namespace)
    if namespace.group == "voice" and namespace.voice_action == "real":
        return _parse_real_voice_command(namespace)
    if namespace.group == "voice":
        return _parse_voice_command(namespace)
    return _parse_llm_command(namespace)
