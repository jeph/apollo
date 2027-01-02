from __future__ import annotations

import argparse
import dataclasses
import pathlib
import re
from typing import TYPE_CHECKING, Literal

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import domain as live_scenes_domain
from apollo_dev.mac import cost as mac_cost
from apollo_dev.mac import domain as mac_domain
from apollo_dev.pip import cost_domain as pip_cost_domain
from apollo_dev.real_voice import domain as real_voice_domain
from apollo_dev.stack import domain as stack_domain
from apollo_dev.voice import domain as voice_domain
from apollo_dev.voice_cases import domain as voice_cases_domain

if TYPE_CHECKING:
    from collections.abc import Callable, Sequence

PILOT_LEDGER = "~/.local/state/apollo-dev/real-pilot-sessions.json"

_ALL_PERCENT = 100
_ALL_COLOR_STEPS = 255
_HAT = re.compile(r"[a-z]+")
_ANDROID_VERSION = re.compile(r"\d+(\.\d+)?")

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
class ScriptOptions:
    raw_json: str | None = None
    file_path: str | None = None
    hears: tuple[str, ...] = ()
    refuse: str | None = None


@dataclasses.dataclass(frozen=True)
class VoiceQueueCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget
    options: ScriptOptions


@dataclasses.dataclass(frozen=True)
class VoiceCheckCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget
    check: voice_domain.Check


@dataclasses.dataclass(frozen=True)
class VoiceChecksCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget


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
class VoiceCueCommand:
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
class SkydiveQueueCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget
    options: ScriptOptions


@dataclasses.dataclass(frozen=True)
class SkydiveCueCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget


@dataclasses.dataclass(frozen=True)
class SkydiveResetCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget


@dataclasses.dataclass(frozen=True)
class SkydiveSessionsCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget


@dataclasses.dataclass(frozen=True)
class SkydiveInspectCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget
    session_id: str | None


@dataclasses.dataclass(frozen=True)
class SkydivePictureCommand:
    compose_file: pathlib.Path | None
    target: ServiceTarget
    session_id: str | None
    output: pathlib.Path


@dataclasses.dataclass(frozen=True)
class VoiceRealCommand:
    compose_file: pathlib.Path | None
    login_host: real_voice_domain.LoginHost
    limits: real_voice_domain.Limits
    port: int


@dataclasses.dataclass(frozen=True)
class RealVoiceSource:
    login_host: real_voice_domain.LoginHost
    limits: real_voice_domain.Limits


@dataclasses.dataclass(frozen=True)
class RecordingsSource:
    folder: pathlib.Path


@dataclasses.dataclass(frozen=True)
class VoiceCasesCommand:
    compose_file: pathlib.Path | None
    source: ServiceTarget | RealVoiceSource | RecordingsSource
    options: voice_cases_domain.Options


@dataclasses.dataclass(frozen=True)
class DeviceUpCommand:
    compose_file: pathlib.Path | None
    task_id: str
    android: str | None


@dataclasses.dataclass(frozen=True)
class DeviceInstallCommand:
    compose_file: pathlib.Path | None
    task_id: str
    apk: pathlib.Path | None
    should_grant: bool


@dataclasses.dataclass(frozen=True)
class DevicePairCommand:
    compose_file: pathlib.Path | None
    task_id: str


@dataclasses.dataclass(frozen=True)
class DeviceTapCommand:
    compose_file: pathlib.Path | None
    task_id: str
    label: str
    nth: int | None


@dataclasses.dataclass(frozen=True)
class DeviceShotCommand:
    compose_file: pathlib.Path | None
    task_id: str
    output: pathlib.Path


@dataclasses.dataclass(frozen=True)
class DeviceRecordCommand:
    compose_file: pathlib.Path | None
    task_id: str
    output: pathlib.Path
    seconds: int


@dataclasses.dataclass(frozen=True)
class DeviceDownCommand:
    compose_file: pathlib.Path | None
    task_id: str


@dataclasses.dataclass(frozen=True)
class MacUpCommand:
    compose_file: pathlib.Path | None
    task_id: str


@dataclasses.dataclass(frozen=True)
class MacInstallCommand:
    compose_file: pathlib.Path | None
    task_id: str
    app: pathlib.Path | None
    should_grant: bool


@dataclasses.dataclass(frozen=True)
class MacRunCommand:
    compose_file: pathlib.Path | None
    task_id: str
    start: mac_domain.AppStart


@dataclasses.dataclass(frozen=True)
class MacShotCommand:
    compose_file: pathlib.Path | None
    task_id: str
    output: pathlib.Path


@dataclasses.dataclass(frozen=True)
class MacRecordCommand:
    compose_file: pathlib.Path | None
    task_id: str
    output: pathlib.Path
    seconds: int


@dataclasses.dataclass(frozen=True)
class MacPairCommand:
    compose_file: pathlib.Path | None
    task_id: str
    app: str
    stack_id: str


@dataclasses.dataclass(frozen=True)
class MacSoundCommand:
    compose_file: pathlib.Path | None
    task_id: str
    file: pathlib.Path | None


@dataclasses.dataclass(frozen=True)
class MacCostCommand:
    compose_file: pathlib.Path | None
    task_id: str
    folder: pathlib.Path
    app: str
    options: mac_cost.Options


@dataclasses.dataclass(frozen=True)
class MacPressCommand:
    compose_file: pathlib.Path | None
    task_id: str
    shortcut: str


@dataclasses.dataclass(frozen=True)
class MacClickCommand:
    compose_file: pathlib.Path | None
    task_id: str
    click: mac_domain.Click


@dataclasses.dataclass(frozen=True)
class MacDragCommand:
    compose_file: pathlib.Path | None
    task_id: str
    drag: mac_domain.Drag


@dataclasses.dataclass(frozen=True)
class MacWindowsCommand:
    compose_file: pathlib.Path | None
    task_id: str


@dataclasses.dataclass(frozen=True)
class MacDownCommand:
    compose_file: pathlib.Path | None
    task_id: str


@dataclasses.dataclass(frozen=True)
class LiveListCommand:
    compose_file: pathlib.Path | None


@dataclasses.dataclass(frozen=True)
class LiveRunCommand:
    compose_file: pathlib.Path | None
    task_id: str
    mac_id: str | None
    options: live_scenes_domain.Options


@dataclasses.dataclass(frozen=True)
class PipDrawCommand:
    compose_file: pathlib.Path | None
    task_id: str
    output: pathlib.Path


@dataclasses.dataclass(frozen=True)
class PipDrawMacCommand:
    compose_file: pathlib.Path | None
    output: pathlib.Path


@dataclasses.dataclass(frozen=True)
class PipCompareCommand:
    compose_file: pathlib.Path | None
    first: pathlib.Path
    second: pathlib.Path
    tolerance: int


@dataclasses.dataclass(frozen=True)
class PipCostCommand:
    compose_file: pathlib.Path | None
    task_id: str
    output: pathlib.Path
    options: pip_cost_domain.Options
    release_apk: pathlib.Path | None
    debug_apk: pathlib.Path | None
    before_apk: pathlib.Path | None


@dataclasses.dataclass(frozen=True)
class PipCompareCostCommand:
    compose_file: pathlib.Path | None
    before: pathlib.Path
    after: pathlib.Path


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
    | VoiceCheckCommand
    | VoiceChecksCommand
    | VoiceAllowanceCommand
    | VoiceResetCommand
    | VoiceCueCommand
    | VoiceCallsCommand
    | VoiceInspectCommand
    | VoiceAudioCommand
)
SkydiveCommand = (
    SkydiveQueueCommand
    | SkydiveCueCommand
    | SkydiveResetCommand
    | SkydiveSessionsCommand
    | SkydiveInspectCommand
    | SkydivePictureCommand
)
DeviceCommand = (
    DeviceUpCommand
    | DeviceInstallCommand
    | DevicePairCommand
    | DeviceTapCommand
    | DeviceShotCommand
    | DeviceRecordCommand
    | DeviceDownCommand
)
MacScreenCommand = (
    MacPressCommand | MacClickCommand | MacDragCommand | MacWindowsCommand
)
MacCommand = (
    MacUpCommand
    | MacInstallCommand
    | MacRunCommand
    | MacPairCommand
    | MacSoundCommand
    | MacShotCommand
    | MacRecordCommand
    | MacCostCommand
    | MacDownCommand
    | MacScreenCommand
)
LiveCommand = LiveListCommand | LiveRunCommand
PipCommand = (
    PipDrawCommand
    | PipDrawMacCommand
    | PipCompareCommand
    | PipCostCommand
    | PipCompareCostCommand
)
ParsedCommand = (
    StackCommand
    | DeviceCommand
    | MacCommand
    | LiveCommand
    | PipCommand
    | LlmCommand
    | VoiceCommand
    | VoiceRealCommand
    | VoiceCasesCommand
    | SkydiveCommand
)

_TARGET_ONLY_VOICE_COMMANDS = {
    "health": VoiceHealthCommand,
    "reset": VoiceResetCommand,
    "cue": VoiceCueCommand,
    "calls": VoiceCallsCommand,
    "checks": VoiceChecksCommand,
}
_TARGET_ONLY_SKYDIVE_COMMANDS = {
    "cue": SkydiveCueCommand,
    "reset": SkydiveResetCommand,
    "sessions": SkydiveSessionsCommand,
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
    logs_parser.add_argument(
        "--tail", type=_positive_int, default=stack_domain.DEFAULT_LOG_TAIL
    )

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


def _build_device_subcommands(
    subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
) -> None:
    device_parser = subparsers.add_parser(
        "device",
        help="Run one Android emulator per task and drive it.",
    )
    device_sub = device_parser.add_subparsers(dest="device_action", required=True)

    def add_action(name: str, summary: str) -> argparse.ArgumentParser:
        action_parser = device_sub.add_parser(name, help=summary)
        action_parser.add_argument("task_id")
        return action_parser

    up_parser = add_action("up", "Create and boot the task's emulator.")
    up_parser.add_argument(
        "--android",
        type=_android_version,
        default=None,
        help=f"Android API level (default: {device_domain.DEFAULT_ANDROID}).",
    )

    install_parser = add_action("install", "Install a build of Apollo Dev.")
    install_parser.add_argument(
        "apk",
        nargs="?",
        type=pathlib.Path,
        default=None,
        help="APK to install (default: this checkout's debug dev build).",
    )
    install_parser.add_argument(
        "--no-grant",
        dest="should_grant",
        action="store_false",
        help="Leave runtime permissions such as the microphone ungranted.",
    )

    add_action("pair", "Pair Apollo Dev with the stack of the same task.")

    tap_parser = add_action("tap", "Tap what carries a label.")
    tap_parser.add_argument("label")
    tap_parser.add_argument(
        "--nth",
        type=_positive_int,
        default=None,
        help="Which one to tap when several carry the label, counting from 1.",
    )

    shot_parser = add_action("shot", "Save a screenshot as PNG.")
    shot_parser.add_argument("output", type=pathlib.Path)

    record_parser = add_action("record", "Record the screen as MP4.")
    record_parser.add_argument("output", type=pathlib.Path)
    record_parser.add_argument(
        "--seconds",
        type=_positive_int,
        default=device_domain.DEFAULT_RECORD_SECONDS,
        help=f"How long to record, up to {device_domain.MAX_RECORD_SECONDS}.",
    )

    add_action("down", "Stop the task's emulator and delete it.")


def _add_point(parser: argparse.ArgumentParser, prefix: str, words: str) -> None:
    for axis, side in (("x", "left"), ("y", "top")):
        parser.add_argument(
            f"{prefix}{axis}",
            metavar=f"{words}{axis}".replace(" ", "-"),
            type=_coordinate,
            help=f"Points from the {side} of the display.",
        )


def _build_mac_subcommands(
    subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
) -> None:
    mac_parser = subparsers.add_parser(
        "mac",
        help="Run one throwaway macOS VM per task and try the Mac app in it.",
    )
    mac_sub = mac_parser.add_subparsers(dest="mac_action", required=True)

    def add_action(name: str, summary: str) -> argparse.ArgumentParser:
        action_parser = mac_sub.add_parser(name, help=summary)
        action_parser.add_argument("task_id")
        return action_parser

    add_action("up", "Create and boot the task's VM, once macOS allows another one.")

    install_parser = add_action("install", "Copy a .app into the VM.")
    install_parser.add_argument(
        "app",
        nargs="?",
        type=pathlib.Path,
        default=None,
        help=".app to install (default: this checkout's debug dev build).",
    )
    install_parser.add_argument(
        "--no-grant",
        dest="should_grant",
        action="store_false",
        help="Leave permissions such as the microphone as they are.",
    )

    def add_app_option(action_parser: argparse.ArgumentParser) -> None:
        action_parser.add_argument(
            "--app",
            type=_app_name,
            default=mac_domain.DEFAULT_APP,
            help=f"Name of the installed app (default: {mac_domain.DEFAULT_APP}).",
        )

    pair_parser = add_action("pair", "Pair an installed app with a stack.")
    add_app_option(pair_parser)
    pair_parser.add_argument(
        "--stack",
        help="Task whose stack to pair with (default: the VM's own task).",
    )

    sound_parser = add_action(
        "sound", "Give the VM a made-up microphone and speaker, and talk into it."
    )
    sound_parser.add_argument(
        "file",
        nargs="?",
        type=pathlib.Path,
        help="Sound file to play once into the microphone.",
    )

    run_parser = add_action("run", "Open an installed app, after quitting it.")
    add_app_option(run_parser)
    run_parser.add_argument(
        "--env",
        dest="environment",
        metavar="NAME=VALUE",
        type=_environment_variable,
        action="append",
        default=[],
        help="Environment variable for the app. Repeat it for more.",
    )
    run_parser.add_argument(
        "arguments", nargs="*", help="Arguments for the app, after --."
    )

    shot_parser = add_action("shot", "Save a screenshot as PNG.")
    shot_parser.add_argument("output", type=pathlib.Path)

    record_parser = add_action("record", "Record the screen as MP4.")
    record_parser.add_argument("output", type=pathlib.Path)
    record_parser.add_argument(
        "--seconds",
        type=_positive_int,
        default=mac_domain.DEFAULT_RECORD_SECONDS,
        help=f"How long to record, up to {mac_domain.MAX_RECORD_SECONDS}.",
    )

    cost_parser = add_action("cost", "Measure what the assistant costs in the VM.")
    add_app_option(cost_parser)
    cost_parser.add_argument(
        "folder",
        type=pathlib.Path,
        help="Folder for a picture and a recording of each.",
    )
    cost_parser.add_argument(
        "--situation",
        dest="situations",
        action="append",
        choices=[str(situation) for situation in mac_cost.Situation],
        help="What to measure. Repeat it for more (default: all).",
    )
    cost_parser.add_argument(
        "--seconds",
        type=_positive_int,
        default=mac_cost.DEFAULT_SECONDS,
        help="How long to measure and then record each (default: %(default)s).",
    )

    press_parser = add_action("press", "Press a key or a shortcut.")
    press_parser.add_argument(
        "keys", help="Such as escape, cmd+v or shift+alt+space, on a US keyboard."
    )

    click_parser = add_action("click", "Click at a point.")
    _add_point(click_parser, "", "")
    click_parser.add_argument(
        "--right",
        dest="button",
        action="store_const",
        const="right",
        default="left",
        help="Use the right button.",
    )
    click_parser.add_argument(
        "--double",
        dest="times",
        action="store_const",
        const=2,
        default=1,
        help="Click twice.",
    )

    drag_parser = add_action("drag", "Drag with the left button.")
    _add_point(drag_parser, "from_", "from ")
    _add_point(drag_parser, "to_", "to ")
    drag_parser.add_argument(
        "--seconds",
        type=float,
        default=mac_domain.DEFAULT_DRAG_SECONDS,
        help=f"How long it takes (default: {mac_domain.DEFAULT_DRAG_SECONDS}).",
    )

    add_action("windows", "List the windows on the screen, the one in front first.")

    add_action("down", "Stop the task's VM and delete it.")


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


def _add_script_args(queue_parser: argparse.ArgumentParser, what: str) -> None:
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
        "--refuse",
        default=None,
        help=f"Refuse the next {what} as 'used_up' or 'not_signed_in'.",
    )


def _build_skydive_subcommands(
    subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
) -> None:
    skydive_parser = subparsers.add_parser(
        "skydive", help="Script and inspect Pilot's sessions with the fake Skydive."
    )
    skydive_sub = skydive_parser.add_subparsers(dest="skydive_action", required=True)

    def add_action(name: str, summary: str) -> argparse.ArgumentParser:
        action_parser = skydive_sub.add_parser(name, help=summary)
        _add_target_args(action_parser, "fake-voice")
        return action_parser

    queue_parser = add_action("queue", "Queue one script per session.")
    _add_script_args(queue_parser, "session")
    add_action("cue", "Let the session go on past its next 'wait_for_cue' step.")
    add_action("sessions", "List the sessions with their pictures and commands.")

    inspect_parser = add_action("inspect", "Show everything about one session.")
    picture_parser = add_action("picture", "Save the latest picture as PNG.")
    for session_parser in (inspect_parser, picture_parser):
        session_parser.add_argument(
            "--session",
            dest="session_id",
            default=None,
            help="Session ID from 'skydive sessions' (default: the latest session).",
        )
    picture_parser.add_argument("--output", type=pathlib.Path, required=True)
    add_action("reset", "The same as 'voice reset', which also forgets Live's calls.")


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
    _add_script_args(queue_parser, "call")
    queue_parser.add_argument(
        "--hears",
        action="append",
        default=[],
        help="What the voice understands and hands over. Repeat for later requests.",
    )

    check_parser = add_action(
        "check", "Queue the next check whether the user has heard a result."
    )
    check_parser.add_argument(
        "--told",
        dest="is_told",
        action="store_true",
        help="The user has heard all of the result.",
    )
    check_parser.add_argument(
        "--delay", type=float, default=0, help="Seconds before it answers."
    )
    check_parser.add_argument(
        "--refuse",
        default=None,
        help="Fail as 'used_up', 'not_signed_in', 'refused' or 'broken_off'.",
    )
    add_action("checks", "List the checks whether the user has heard a result.")

    allowance_parser = add_action("allowance", "Set how much voice time is used up.")
    allowance_parser.add_argument("--used-percent", type=int, required=True)
    allowance_parser.add_argument(
        "--resets-at",
        type=int,
        default=None,
        help="Unix time in seconds (default: in two days).",
    )

    add_action("reset", "Hang up and forget scripts, calls, checks and the allowance.")
    add_action("cue", "Let the call go on past its next 'wait_for_cue' step.")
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
    _add_voice_cases_args(
        voice_sub.add_parser(
            "cases",
            help="Hold calls and judge whether the voice tells what it is sent.",
        )
    )


def _add_login_args(parser: argparse.ArgumentParser, *, is_required: bool) -> None:
    parser.add_argument(
        "--login-host",
        required=is_required,
        help="SSH host with a Hermes that is signed in to ChatGPT.",
    )
    parser.add_argument(
        "--login-path",
        default=real_voice_domain.DEFAULT_LOGIN_PATH,
        help="Where that Hermes keeps its login (default: %(default)s).",
    )
    parser.add_argument(
        "--max-used-percent",
        type=_percent,
        default=real_voice_domain.DEFAULT_MAX_USED_PERCENT,
        help="Refuse calls once this much of the allowance is used "
        "(default: %(default)s).",
    )


def _add_voice_cases_args(cases_parser: argparse.ArgumentParser) -> None:
    _add_target_args(cases_parser, "voice")
    _add_login_args(cases_parser, is_required=False)
    cases_parser.add_argument(
        "--recordings",
        type=pathlib.Path,
        help="Judge the recordings in this folder again instead of calling.",
    )
    cases_parser.add_argument(
        "--case",
        dest="names",
        action="append",
        default=[],
        help="Name of a case. Repeat it for more (default: all).",
    )
    cases_parser.add_argument(
        "--runs",
        type=_positive_int,
        default=1,
        help="Calls per case (default: %(default)s).",
    )
    cases_parser.add_argument(
        "--cases-file", type=pathlib.Path, help="JSON file with your own cases."
    )
    cases_parser.add_argument(
        "--instructions",
        type=pathlib.Path,
        help="Text file to try instead of the plugin's instructions.",
    )
    cases_parser.add_argument("--model", help="Model to try instead of the plugin's.")
    cases_parser.add_argument("--voice", help="Voice to try instead of the plugin's.")
    cases_parser.add_argument(
        "--speaker",
        default=voice_cases_domain.DEFAULT_SPEAKER,
        help="macOS voice that speaks for the user (default: %(default)s).",
    )
    cases_parser.add_argument(
        "--output",
        type=pathlib.Path,
        help="Folder for the recordings (default: a new temporary one).",
    )


def _add_real_voice_args(real_parser: argparse.ArgumentParser) -> None:
    _add_login_args(real_parser, is_required=True)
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
        help="Hang up after this time (default: %(default)s). Not for Pilot.",
    )


def _positive_int(raw: str) -> int:
    value = int(raw)
    if value < 1:
        msg = f"{raw} is not above 0"
        raise argparse.ArgumentTypeError(msg)
    return value


def _coordinate(raw: str) -> int:
    if not raw.isdecimal():
        msg = f"{raw!r} is not a whole number of points"
        raise argparse.ArgumentTypeError(msg)
    return int(raw)


def _environment_variable(raw: str) -> tuple[str, str]:
    name, separator, value = raw.partition("=")
    if not name or not separator:
        msg = f"{raw!r} is not NAME=VALUE"
        raise argparse.ArgumentTypeError(msg)
    return name, value


def _app_name(raw: str) -> str:
    name = raw.rstrip("/")
    if "/" in name or not name.endswith(".app"):
        msg = f"{raw!r} is not the name of an installed app, such as 'Apollo Dev.app'"
        raise argparse.ArgumentTypeError(msg)
    return name


def _android_version(raw: str) -> str:
    if not _ANDROID_VERSION.fullmatch(raw):
        msg = f"{raw!r} is not an API level such as 36 or 37.0"
        raise argparse.ArgumentTypeError(msg)
    return raw


def _color_steps(raw: str) -> int:
    value = int(raw)
    if not 0 <= value <= _ALL_COLOR_STEPS:
        msg = f"{raw} is not between 0 and {_ALL_COLOR_STEPS}"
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
        description=(
            "Control Apollo's local Docker stack, Android emulators, Mac VMs, fake-llm "
            "and fake-voice."
        ),
    )
    parser.add_argument(
        "--compose-file",
        type=pathlib.Path,
        default=None,
        help="Override path to docker-compose.yml.",
    )
    subparsers = parser.add_subparsers(dest="group", required=True)
    _build_stack_subcommands(subparsers)
    _build_device_subcommands(subparsers)
    _build_mac_subcommands(subparsers)
    _build_llm_subcommands(subparsers)
    _build_voice_subcommands(subparsers)
    _build_skydive_subcommands(subparsers)
    _build_live_subcommands(subparsers)
    _build_pip_subcommands(subparsers)
    return parser


def _build_pip_subcommands(
    subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
) -> None:
    pip_parser = subparsers.add_parser(
        "pip", help="Check that Pip stays as he is, and is the same on a Mac."
    )
    pip_sub = pip_parser.add_subparsers(dest="pip_action", required=True)

    draw_parser = pip_sub.add_parser(
        "draw",
        help="Build this checkout and draw every picture of Pip on the emulator.",
    )
    draw_parser.add_argument("task_id", help="Task ID of the emulator.")
    draw_parser.add_argument(
        "output", type=pathlib.Path, help="Folder to create for the pictures."
    )

    draw_mac_parser = pip_sub.add_parser(
        "draw-mac",
        help="Build this checkout and draw the same pictures with this Mac's Metal.",
    )
    draw_mac_parser.add_argument(
        "output", type=pathlib.Path, help="Folder to create for the pictures."
    )

    compare_parser = pip_sub.add_parser(
        "compare",
        help="Compare two folders of pictures. Fails if they differ.",
    )
    compare_parser.add_argument("first", type=pathlib.Path)
    compare_parser.add_argument("second", type=pathlib.Path)
    compare_parser.add_argument(
        "--tolerance",
        type=_color_steps,
        default=0,
        help=(
            "Largest difference of a pixel's colour or opacity to accept, from 0 to "
            f"{_ALL_COLOR_STEPS} (default: %(default)s)."
        ),
    )

    _add_pip_cost_parsers(pip_sub)


def _add_pip_cost_parsers(
    pip_subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
) -> None:
    cost_parser = pip_subparsers.add_parser(
        "cost",
        help=(
            "Measure what a release build draws, computes and allocates for Pip. "
            "The app must be paired with the task's stack."
        ),
    )
    cost_parser.add_argument("task_id", help="Task ID of the stack and the emulator.")
    cost_parser.add_argument(
        "output", type=pathlib.Path, help="JSON file to write, with pictures beside it."
    )
    cost_parser.add_argument(
        "--situation",
        dest="situations",
        action="append",
        choices=[str(situation) for situation in pip_cost_domain.Situation],
        help="What to measure. Repeat it for more (default: all).",
    )
    cost_parser.add_argument(
        "--repeats",
        type=int,
        default=pip_cost_domain.DEFAULT_REPEATS,
        help="How often to measure each situation (default: %(default)s).",
    )
    cost_parser.add_argument(
        "--seconds",
        type=int,
        default=pip_cost_domain.DEFAULT_SECONDS,
        help="How long to count frames each time (default: %(default)s).",
    )
    cost_parser.add_argument(
        "--hat",
        default=pip_cost_domain.DEFAULT_HAT,
        help=(
            f"The hat he wears, or '{pip_cost_domain.NO_HAT}' (default: %(default)s)."
        ),
    )
    for name in ("release", "debug"):
        cost_parser.add_argument(
            f"--{name}-apk",
            type=pathlib.Path,
            help=f"The {name} dev build (default: the one of this checkout).",
        )
    cost_parser.add_argument(
        "--before-apk",
        type=pathlib.Path,
        help=(
            "A release dev build to measure in turn with the other and compare it "
            "with. Its file ends in '.before.json'."
        ),
    )
    compare_parser = pip_subparsers.add_parser(
        "compare-cost",
        help="Compare two files of 'pip cost', and fail if anything got worse.",
    )
    compare_parser.add_argument("before", type=pathlib.Path)
    compare_parser.add_argument("after", type=pathlib.Path)


def _build_live_subcommands(
    subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
) -> None:
    live_parser = subparsers.add_parser(
        "live", help="Play Live calls on an emulator or a Mac VM and check them."
    )
    live_subparsers = live_parser.add_subparsers(dest="live_action", required=True)
    live_subparsers.add_parser(
        "list", help="Print every scene with what must be seen in it."
    )
    run_parser = live_subparsers.add_parser(
        "run",
        help=(
            "Play scenes on the task's emulator or in a Mac VM, whose app must be a "
            "debug build that is paired with the task's stack."
        ),
    )
    run_parser.add_argument("task_id", help="Task ID of the stack and the emulator.")
    run_parser.add_argument(
        "--mac",
        dest="mac_id",
        metavar="VM",
        help=(
            "Play the Mac's scenes in the VM of this task ID instead of using the "
            "emulator. Run 'mac sound' and 'mac pair' for it first."
        ),
    )
    run_parser.add_argument(
        "--scene",
        dest="names",
        action="append",
        default=[],
        help="Name of a scene. Repeat it for more (default: all).",
    )
    run_parser.add_argument(
        "--output",
        type=pathlib.Path,
        help=(
            "Folder for pictures and results, which keeps the results of earlier "
            "runs (default: a new temporary one)."
        ),
    )


def _extract_target(namespace: argparse.Namespace) -> ServiceTarget:
    task_id = namespace.task_id
    url = namespace.url
    if (task_id is None) == (url is None):
        msg = "Provide exactly one of <task-id> or --url."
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


def _parse_device_command(namespace: argparse.Namespace) -> DeviceCommand:
    compose_file = namespace.compose_file
    task_id = namespace.task_id
    match namespace.device_action:
        case "up":
            command = DeviceUpCommand(compose_file, task_id, namespace.android)
        case "install":
            command = DeviceInstallCommand(
                compose_file, task_id, namespace.apk, namespace.should_grant
            )
        case "pair":
            command = DevicePairCommand(compose_file, task_id)
        case "tap":
            command = DeviceTapCommand(
                compose_file, task_id, namespace.label, namespace.nth
            )
        case "shot":
            command = DeviceShotCommand(compose_file, task_id, namespace.output)
        case "record":
            command = DeviceRecordCommand(
                compose_file, task_id, namespace.output, namespace.seconds
            )
        case "down":
            command = DeviceDownCommand(compose_file, task_id)
        case action:
            msg = f"Unknown device action: {action!r}."
            raise UsageError(msg)
    return command


def _parse_mac_screen_command(namespace: argparse.Namespace) -> MacScreenCommand:
    compose_file = namespace.compose_file
    task_id = namespace.task_id
    match namespace.mac_action:
        case "press":
            command = MacPressCommand(compose_file, task_id, namespace.keys)
        case "click":
            click = mac_domain.Click(
                mac_domain.Point(namespace.x, namespace.y),
                namespace.button,
                namespace.times,
            )
            command = MacClickCommand(compose_file, task_id, click)
        case "drag":
            drag = mac_domain.Drag(
                mac_domain.Point(namespace.from_x, namespace.from_y),
                mac_domain.Point(namespace.to_x, namespace.to_y),
                namespace.seconds,
            )
            command = MacDragCommand(compose_file, task_id, drag)
        case "windows":
            command = MacWindowsCommand(compose_file, task_id)
        case action:
            msg = f"Unknown mac action: {action!r}."
            raise UsageError(msg)
    return command


def _parse_mac_command(namespace: argparse.Namespace) -> MacCommand:
    compose_file = namespace.compose_file
    task_id = namespace.task_id
    match namespace.mac_action:
        case "up":
            command = MacUpCommand(compose_file, task_id)
        case "install":
            command = MacInstallCommand(
                compose_file, task_id, namespace.app, namespace.should_grant
            )
        case "run":
            start = mac_domain.AppStart(
                namespace.app,
                dict(namespace.environment),
                tuple(namespace.arguments),
            )
            command = MacRunCommand(compose_file, task_id, start)
        case "pair":
            command = MacPairCommand(
                compose_file, task_id, namespace.app, namespace.stack or task_id
            )
        case "sound":
            command = MacSoundCommand(compose_file, task_id, namespace.file)
        case "shot":
            command = MacShotCommand(compose_file, task_id, namespace.output)
        case "record":
            command = MacRecordCommand(
                compose_file, task_id, namespace.output, namespace.seconds
            )
        case "cost":
            situations = namespace.situations or mac_cost.Situation
            options = mac_cost.Options(
                namespace.seconds, tuple(map(mac_cost.Situation, situations))
            )
            command = MacCostCommand(
                compose_file, task_id, namespace.folder, namespace.app, options
            )
        case "down":
            command = MacDownCommand(compose_file, task_id)
        case _:
            command = _parse_mac_screen_command(namespace)
    return command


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
    return LlmResetCommand(compose_file=compose_file, target=target)


def _script_options(
    namespace: argparse.Namespace, hears: tuple[str, ...] = ()
) -> ScriptOptions:
    return ScriptOptions(
        raw_json=namespace.raw_json,
        file_path=namespace.file_path,
        hears=hears,
        refuse=namespace.refuse,
    )


def _parse_skydive_command(namespace: argparse.Namespace) -> SkydiveCommand:
    action = namespace.skydive_action
    compose_file = namespace.compose_file
    target = _extract_target(namespace)
    if action in _TARGET_ONLY_SKYDIVE_COMMANDS:
        command = _TARGET_ONLY_SKYDIVE_COMMANDS[action]
        return command(compose_file=compose_file, target=target)
    if action == "queue":
        return SkydiveQueueCommand(compose_file, target, _script_options(namespace))
    if action == "inspect":
        return SkydiveInspectCommand(compose_file, target, namespace.session_id)
    return SkydivePictureCommand(
        compose_file, target, namespace.session_id, namespace.output
    )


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
            options=_script_options(namespace, hears=tuple(namespace.hears)),
        )
    if action == "check":
        return VoiceCheckCommand(
            compose_file=compose_file,
            target=target,
            check=voice_domain.Check(
                is_told=namespace.is_told,
                delay_seconds=namespace.delay,
                refuse_as=namespace.refuse,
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
    return VoiceAudioCommand(
        compose_file=compose_file,
        target=target,
        call_id=namespace.call_id,
        output=namespace.output,
    )


def _parse_real_voice_command(namespace: argparse.Namespace) -> VoiceRealCommand:
    return VoiceRealCommand(
        compose_file=namespace.compose_file,
        login_host=real_voice_domain.LoginHost(
            namespace.login_host, namespace.login_path
        ),
        limits=real_voice_domain.Limits(
            namespace.max_seconds,
            namespace.max_used_percent,
        ),
        port=namespace.port,
    )


def _parse_voice_cases_command(namespace: argparse.Namespace) -> VoiceCasesCommand:
    return VoiceCasesCommand(
        compose_file=namespace.compose_file,
        source=_voice_cases_source(namespace),
        options=voice_cases_domain.Options(
            names=tuple(namespace.names),
            runs=namespace.runs,
            cases_file=namespace.cases_file,
            instructions=namespace.instructions,
            model=namespace.model,
            voice=namespace.voice,
            speaker=namespace.speaker,
            output=namespace.output,
        ),
    )


def _voice_cases_source(
    namespace: argparse.Namespace,
) -> ServiceTarget | RealVoiceSource | RecordingsSource:
    sources = (
        namespace.task_id,
        namespace.url,
        namespace.login_host,
        namespace.recordings,
    )
    if sum(source is not None for source in sources) != 1:
        msg = "Provide exactly one of <task-id>, --url, --login-host or --recordings."
        raise UsageError(msg)
    if namespace.recordings is not None:
        return RecordingsSource(namespace.recordings)
    if namespace.login_host is not None:
        return RealVoiceSource(
            real_voice_domain.LoginHost(namespace.login_host, namespace.login_path),
            real_voice_domain.Limits(
                voice_cases_domain.MAX_CALL_SECONDS, namespace.max_used_percent
            ),
        )
    return _extract_target(namespace)


def _parse_live_command(namespace: argparse.Namespace) -> LiveCommand:
    if namespace.live_action == "list":
        return LiveListCommand(namespace.compose_file)
    return LiveRunCommand(
        namespace.compose_file,
        namespace.task_id,
        namespace.mac_id,
        live_scenes_domain.Options(tuple(namespace.names), namespace.output),
    )


def _parse_pip_command(namespace: argparse.Namespace) -> PipCommand:
    if namespace.pip_action == "draw":
        return PipDrawCommand(
            namespace.compose_file, namespace.task_id, namespace.output
        )
    if namespace.pip_action == "draw-mac":
        return PipDrawMacCommand(namespace.compose_file, namespace.output)
    if namespace.pip_action == "compare":
        return PipCompareCommand(
            namespace.compose_file,
            namespace.first,
            namespace.second,
            namespace.tolerance,
        )
    if namespace.pip_action == "compare-cost":
        return PipCompareCostCommand(
            namespace.compose_file, namespace.before, namespace.after
        )
    return _parse_pip_cost_command(namespace)


def _parse_pip_cost_command(namespace: argparse.Namespace) -> PipCostCommand:
    limits = pip_cost_domain
    if namespace.repeats < limits.MIN_REPEATS:
        msg = f"--repeats must be at least {limits.MIN_REPEATS} to show the spread."
        raise UsageError(msg)
    if not limits.MIN_SECONDS <= namespace.seconds <= limits.MAX_SECONDS:
        msg = f"--seconds must be from {limits.MIN_SECONDS} to {limits.MAX_SECONDS}."
        raise UsageError(msg)
    if not _HAT.fullmatch(namespace.hat):
        msg = f"{namespace.hat!r} is not the name of a hat."
        raise UsageError(msg)
    wanted = namespace.situations or list(limits.Situation)
    return PipCostCommand(
        namespace.compose_file,
        namespace.task_id,
        namespace.output,
        limits.Options(
            namespace.repeats,
            namespace.seconds,
            namespace.hat,
            tuple(situation for situation in limits.Situation if situation in wanted),
        ),
        release_apk=namespace.release_apk,
        debug_apk=namespace.debug_apk,
        before_apk=namespace.before_apk,
    )


def _parse_any_voice_command(
    namespace: argparse.Namespace,
) -> VoiceCommand | VoiceRealCommand | VoiceCasesCommand:
    if namespace.voice_action == "real":
        return _parse_real_voice_command(namespace)
    if namespace.voice_action == "cases":
        return _parse_voice_cases_command(namespace)
    return _parse_voice_command(namespace)


_GROUP_PARSERS: dict[str, Callable[[argparse.Namespace], ParsedCommand]] = {
    "stack": _parse_stack_command,
    "device": _parse_device_command,
    "mac": _parse_mac_command,
    "llm": _parse_llm_command,
    "voice": _parse_any_voice_command,
    "skydive": _parse_skydive_command,
    "live": _parse_live_command,
    "pip": _parse_pip_command,
}


def parse_args(argv: Sequence[str] | None = None) -> ParsedCommand:
    namespace = build_parser().parse_args(argv)
    return _GROUP_PARSERS[namespace.group](namespace)
