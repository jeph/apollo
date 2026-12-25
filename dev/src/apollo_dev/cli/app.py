from __future__ import annotations

import dataclasses
import importlib
import json
import os
import pathlib
import shlex
import sys
import time
from collections.abc import Callable, Mapping
from typing import TextIO

import httpx

from apollo_dev.cli import parser
from apollo_dev.device import (
    adb_adapter,
    android_sdk,
    clock_adapter,
    emulator_adapter,
    hermes_pairing_adapter,
)
from apollo_dev.device import domain as device_domain
from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.live_scenes import command as live_scenes
from apollo_dev.live_scenes import domain as live_scenes_domain
from apollo_dev.live_scenes import hermes_adapter, machine_adapter, stage
from apollo_dev.llm import domain as llm_domain
from apollo_dev.llm import http_adapter as llm_http_adapter
from apollo_dev.llm import schemas as llm_schemas
from apollo_dev.real_voice import clock_adapter as real_voice_clock_adapter
from apollo_dev.real_voice import domain as real_voice_domain
from apollo_dev.real_voice import http_adapter as real_voice_http_adapter
from apollo_dev.real_voice import schemas as real_voice_schemas
from apollo_dev.real_voice import ssh_adapter as real_voice_ssh_adapter
from apollo_dev.stack import (
    compose_adapter,
    media_ports_adapter,
    relay_http_adapter,
)
from apollo_dev.stack import domain as stack_domain
from apollo_dev.voice import domain as voice_domain
from apollo_dev.voice import http_adapter as voice_http_adapter
from apollo_dev.voice import schemas as voice_schemas

_DEFAULT_HTTP_TIMEOUT_SECONDS = 15.0
_EXIT_OK = 0
_EXIT_RUNTIME_ERROR = 1
_EXIT_VALIDATION_ERROR = 2

LlmControllerFactory = Callable[[str], llm_domain.LlmController]
VoiceControllerFactory = Callable[[str], voice_domain.VoiceController]
DeviceControllerFactory = Callable[[], device_domain.DeviceController]
RealVoiceServer = Callable[[parser.VoiceRealCommand, Callable[[int], None]], None]
VoiceCasesRunner = Callable[
    [parser.VoiceCasesCommand, Callable[[parser.ServiceTarget], str]], int
]


@dataclasses.dataclass(frozen=True)
class VoiceRunners:
    serve_real: RealVoiceServer
    run_cases: VoiceCasesRunner


def default_compose_file() -> pathlib.Path:
    return pathlib.Path(__file__).resolve().parents[3] / "docker-compose.yml"


def default_apk() -> pathlib.Path:
    outputs = pathlib.Path(__file__).resolve().parents[4] / "app/build/app/outputs"
    return outputs / "flutter-apk/app-dev-debug.apk"


def format_env_endpoints(endpoints: stack_domain.StackEndpoints) -> str:
    voice_port = endpoints.fake_voice_port
    pairs = (
        ("PROJECT", endpoints.project),
        ("RELAY_PORT", str(endpoints.relay_port)),
        ("FAKE_LLM_PORT", str(endpoints.fake_llm_port)),
        ("FAKE_VOICE_PORT", "" if voice_port is None else str(voice_port)),
        ("RELAY_HTTP_URL", endpoints.relay_http_url),
        ("RELAY_WS_URL", endpoints.relay_ws_url),
        ("FAKE_LLM_URL", endpoints.fake_llm_url),
        ("FAKE_VOICE_URL", endpoints.fake_voice_url or ""),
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
            raise fakes_domain.SchemaError(msg) from error
    return decoded


def _read_queue_file(file_path: str, stdin: TextIO) -> str:
    if file_path == "-":
        return stdin.read()
    try:
        return pathlib.Path(file_path).read_text(encoding="utf-8")
    except OSError as error:
        msg = f"Failed to read queue file {file_path!r}: {error}"
        raise parser.UsageError(msg) from error


def _reply_fields(options: parser.LlmQueueOptions) -> dict[str, object]:
    fields: dict[str, object] = {}
    if options.content is not None:
        fields["content"] = options.content
    if options.reasoning is not None:
        fields["reasoning_content"] = options.reasoning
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
    if options.raw_json is not None and options.file_path is not None:
        msg = "Specify only one of --json or --file."
        raise parser.UsageError(msg)

    fields = _reply_fields(options)
    if (options.raw_json is not None or options.file_path is not None) and (
        fields or options.tool_calls
    ):
        msg = "Cannot mix --json/--file with single-reply flags."
        raise parser.UsageError(msg)
    if options.raw_json is not None:
        return llm_schemas.parse_queue_payload_json(options.raw_json)
    if options.file_path is not None:
        payload = _read_queue_file(options.file_path, stdin)
        return llm_schemas.parse_queue_payload_json(payload)
    if options.tool_calls:
        fields["tool_calls"] = _decode_tool_calls(options.tool_calls)
    if not fields:
        msg = (
            "Provide a reply via --content/--reasoning/--tool-call/--status-code, "
            "or a batch payload via --json or --file."
        )
        raise parser.UsageError(msg)

    return (llm_schemas.parse_reply_fields(fields),)


def resolve_voice_scripts(
    options: parser.VoiceQueueOptions,
    stdin: TextIO,
) -> tuple[Mapping[str, object], ...]:
    has_flags = bool(options.hears) or options.refuse is not None
    sources = (options.raw_json is not None, options.file_path is not None, has_flags)
    if sum(sources) != 1:
        msg = "Provide exactly one of --json, --file or --hears/--refuse."
        raise parser.UsageError(msg)
    if options.raw_json is not None:
        return voice_schemas.parse_scripts_json(options.raw_json)
    if options.file_path is not None:
        payload = _read_queue_file(options.file_path, stdin)
        return voice_schemas.parse_scripts_json(payload)
    script: dict[str, object] = {}
    if options.hears:
        script["hears"] = list(options.hears)
    if options.refuse is not None:
        script["refuse"] = {"as": options.refuse}
    return (script,)


def _save_recording(recording: voice_domain.Recording, output: pathlib.Path) -> None:
    try:
        output.write_bytes(recording.wav)
    except OSError as error:
        msg = f"Failed to write {str(output)!r}: {error}"
        raise parser.UsageError(msg) from error


@dataclasses.dataclass(frozen=True)
class Streams:
    stdin: TextIO
    stdout: TextIO
    stderr: TextIO


@dataclasses.dataclass(frozen=True)
class Controllers:
    stack: stack_domain.StackController
    create_device: DeviceControllerFactory
    create_llm: LlmControllerFactory
    create_voice: VoiceControllerFactory


class CliApp:
    def __init__(
        self,
        controllers: Controllers,
        voice_runners: VoiceRunners,
        streams: Streams,
    ) -> None:
        self._stack = controllers.stack
        self._create_device = controllers.create_device
        self._llm_factory = controllers.create_llm
        self._voice_factory = controllers.create_voice
        self._voice_runners = voice_runners
        self._streams = streams

    def execute(self, command: parser.ParsedCommand) -> int:
        if isinstance(command, parser.StackCommand):
            code = self._execute_stack(command)
        elif isinstance(command, parser.DeviceCommand):
            code = self._execute_device(command)
        elif isinstance(command, parser.LiveCommand):
            code = self._execute_live(command)
        elif isinstance(command, parser.VoiceRealCommand):
            code = self._handle_voice_real(command)
        elif isinstance(command, parser.VoiceCasesCommand):
            code = self._handle_voice_cases(command)
        elif isinstance(command, parser.VoiceCommand):
            code = self._execute_voice(command)
        else:
            code = self._execute_llm(command)
        return code

    def _execute_live(self, command: parser.LiveCommand) -> int:
        if isinstance(command, parser.LiveListCommand):
            return live_scenes.list_scenes(self._streams.stdout)
        task_id = command.task_id
        ports = stage.Ports(
            phone=adb_adapter.AdbPhone(
                android_sdk.locate(os.environ, pathlib.Path.home()).adb
            ),
            voice=self._voice_factory(self._stack.resolve_url(task_id, "fake-voice")),
            llm=self._llm_factory(self._stack.resolve_url(task_id, "fake-llm")),
            hermes=hermes_adapter.StackHermes(self._stack, task_id),
            clock=clock_adapter.SystemClock(),
        )
        return live_scenes.play_scenes(
            self._create_device().find(task_id).serial,
            ports,
            machine_adapter.LocalMachine(),
            command.options,
            self._streams.stdout,
        )

    def _execute_stack(self, command: parser.StackCommand) -> int:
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

    def _execute_device(self, command: parser.DeviceCommand) -> int:
        devices = self._create_device()
        task_id = command.task_id
        match command:
            case parser.DeviceUpCommand(android=android):
                result = devices.up(task_id, android)
            case parser.DeviceInstallCommand(apk=apk, should_grant=should_grant):
                result = devices.install(
                    task_id,
                    default_apk() if apk is None else apk,
                    should_grant=should_grant,
                )
            case parser.DevicePairCommand():
                result = devices.pair(task_id)
            case parser.DeviceTapCommand(label=label, nth=nth):
                result = devices.tap(task_id, label, nth)
            case parser.DeviceShotCommand(output=output):
                result = devices.shot(task_id, output)
            case parser.DeviceRecordCommand(output=output, seconds=seconds):
                result = devices.record(task_id, output, seconds)
            case parser.DeviceDownCommand():
                result = devices.down(task_id)
        return self._write_json(dataclasses.asdict(result))

    def _execute_llm(self, command: parser.LlmCommand) -> int:
        if isinstance(command, parser.LlmQueueCommand):
            replies = resolve_queue_replies(command.options, self._streams.stdin)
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

    def _queue_voice(
        self, command: parser.VoiceQueueCommand | parser.VoiceLookCommand
    ) -> int:
        if isinstance(command, parser.VoiceLookCommand):
            result = self._resolve_voice_controller(command.target).queue_look(
                command.look
            )
        else:
            scripts = resolve_voice_scripts(command.options, self._streams.stdin)
            result = self._resolve_voice_controller(command.target).queue_scripts(
                scripts
            )
        return self._write_json(dataclasses.asdict(result))

    def _execute_voice(self, command: parser.VoiceCommand) -> int:
        if isinstance(command, parser.VoiceQueueCommand | parser.VoiceLookCommand):
            return self._queue_voice(command)
        controller = self._resolve_voice_controller(command.target)
        payload: object
        match command:
            case parser.VoiceHealthCommand():
                payload = dataclasses.asdict(controller.health())
            case parser.VoiceAllowanceCommand():
                allowance = voice_domain.Allowance(
                    command.used_percent, command.resets_at
                )
                payload = dataclasses.asdict(controller.set_allowance(allowance))
            case parser.VoiceResetCommand():
                payload = dataclasses.asdict(controller.reset())
            case parser.VoiceCueCommand():
                payload = dataclasses.asdict(controller.cue())
            case parser.VoiceLooksCommand():
                payload = {
                    "looks": [dataclasses.asdict(look) for look in controller.looks()]
                }
            case parser.VoiceCallsCommand():
                payload = {
                    "calls": [dataclasses.asdict(call) for call in controller.calls()]
                }
            case parser.VoiceInspectCommand():
                payload = dataclasses.asdict(controller.call(command.call_id))
            case parser.VoiceAudioCommand():
                recording = controller.recording(command.call_id)
                _save_recording(recording, command.output)
                payload = {
                    "call_id": recording.call_id,
                    "output": str(command.output),
                }
        return self._write_json(payload)

    def _handle_voice_real(self, command: parser.VoiceRealCommand) -> int:
        def announce(port: int) -> None:
            self._write_json(
                {
                    "url": f"http://127.0.0.1:{port}",
                    "live_dev_url": f"http://host.docker.internal:{port}",
                }
            )
            self._streams.stdout.flush()

        self._voice_runners.serve_real(command, announce)
        return _EXIT_OK

    def _handle_voice_cases(self, command: parser.VoiceCasesCommand) -> int:
        return self._voice_runners.run_cases(
            command, lambda target: self._resolve_url(target, "fake-voice")
        )

    def _handle_stack_up(self, command: parser.StackUpCommand) -> int:
        endpoints = self._stack.up(command.task_id)
        if command.output_format == "env":
            self._streams.stdout.write(format_env_endpoints(endpoints) + "\n")
            return _EXIT_OK
        return self._write_json(dataclasses.asdict(endpoints))

    def _handle_stack_info(self, command: parser.StackInfoCommand) -> int:
        info = self._stack.info(command.task_id)
        if command.output_format == "env":
            self._streams.stdout.write(format_env_endpoints(info.endpoints) + "\n")
            return _EXIT_OK
        return self._write_json(dataclasses.asdict(info))

    def _handle_stack_health(self, command: parser.StackHealthCommand) -> int:
        health = self._stack.health(command.task_id)
        return self._write_json(dataclasses.asdict(health))

    def _resolve_llm_controller(
        self,
        target: parser.ServiceTarget,
    ) -> llm_domain.LlmController:
        return self._llm_factory(self._resolve_url(target, "fake-llm"))

    def _resolve_voice_controller(
        self,
        target: parser.ServiceTarget,
    ) -> voice_domain.VoiceController:
        return self._voice_factory(self._resolve_url(target, "fake-voice"))

    def _resolve_url(
        self,
        target: parser.ServiceTarget,
        service: stack_domain.ReachableService,
    ) -> str:
        if target.url is not None:
            return target.url
        if target.task_id is None:
            msg = "Provide either <task-id> or --url."
            raise parser.UsageError(msg)
        return self._stack.resolve_url(target.task_id, service)

    def _write_json(self, payload: object) -> int:
        self._streams.stdout.write(json.dumps(payload, indent=2) + "\n")
        return _EXIT_OK


def _device_controller(
    stack: stack_domain.StackController,
) -> device_domain.DeviceController:
    # gRPC would slow down every other command.
    clipboard = importlib.import_module("apollo_dev.device.grpc_clipboard_adapter")
    sdk = android_sdk.locate(os.environ, pathlib.Path.home())
    return device_domain.DeviceController(
        device_domain.DevicePorts(
            emulators=emulator_adapter.LocalEmulators(sdk),
            phone=adb_adapter.AdbPhone(sdk.adb),
            clipboard=clipboard.EmulatorClipboard(sdk),
            pairing=hermes_pairing_adapter.StackPairingHost(stack),
            clock=clock_adapter.SystemClock(),
        )
    )


def _voice_runners(out: TextIO, err: TextIO) -> VoiceRunners:
    def real_calls(
        login_host: real_voice_domain.LoginHost, limits: real_voice_domain.Limits
    ) -> real_voice_domain.RealCalls:
        return real_voice_domain.RealCalls(
            real_voice_ssh_adapter.SshChatGpt(login_host),
            limits,
            read_used_share=real_voice_schemas.read_used_share,
            clock=real_voice_clock_adapter.SystemClock(),
            report=lambda line: print(
                time.strftime("%H:%M:%S"), line, file=err, flush=True
            ),
        )

    def serve_real(
        command: parser.VoiceRealCommand, announce: Callable[[int], None]
    ) -> None:
        calls = real_calls(command.login_host, command.limits)
        real_voice_http_adapter.serve(calls, command.port, announce=announce)

    def run_cases(
        command: parser.VoiceCasesCommand,
        resolve_url: Callable[[parser.ServiceTarget], str],
    ) -> int:
        # Its WebRTC library would slow down every other command.
        cases = importlib.import_module("apollo_dev.voice_cases.command")
        match command.source:
            case parser.RecordingsSource(folder=folder):
                return cases.judge_again(folder, command.options, out)
            case parser.RealVoiceSource(login_host=login_host, limits=limits):
                calls = real_calls(login_host, limits)
                with real_voice_http_adapter.serving_in_background(calls) as port:
                    return cases.hold_calls(
                        f"http://127.0.0.1:{port}", command.options, out, calls.forget
                    )
            case parser.ServiceTarget() as target:
                return cases.hold_calls(resolve_url(target), command.options, out)

    return VoiceRunners(serve_real, run_cases)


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
            voice_health=voice_http_adapter.HttpStackVoiceHealthChecker(http_client),
            media_ports=media_ports_adapter.FreeMediaPorts(),
        )

        def create_llm_controller(base_url: str) -> llm_domain.LlmController:
            client = llm_http_adapter.HttpFakeLlmClient(base_url, http_client)
            return llm_domain.LlmController(client)

        def create_voice_controller(base_url: str) -> voice_domain.VoiceController:
            client = voice_http_adapter.HttpFakeVoiceClient(base_url, http_client)
            return voice_domain.VoiceController(client)

        app = CliApp(
            controllers=Controllers(
                stack=stack_controller,
                create_device=lambda: _device_controller(stack_controller),
                create_llm=create_llm_controller,
                create_voice=create_voice_controller,
            ),
            voice_runners=_voice_runners(out_stream, err_stream),
            streams=Streams(stdin=in_stream, stdout=out_stream, stderr=err_stream),
        )
        try:
            return app.execute(command)
        except (
            parser.UsageError,
            stack_domain.InvalidTaskIdError,
            stack_domain.InvalidArgumentError,
            fakes_domain.SchemaError,
            live_scenes_domain.UnknownSceneError,
        ) as error:
            err_stream.write(f"error: {error}\n")
            return _EXIT_VALIDATION_ERROR
        except (
            stack_domain.CommandFailedError,
            stack_domain.EndpointResolutionError,
            stack_domain.HealthCheckError,
            device_domain.DeviceError,
            fakes_domain.TransportError,
            voice_domain.UnknownCallError,
        ) as error:
            err_stream.write(f"error: {error}\n")
            return _EXIT_RUNTIME_ERROR
