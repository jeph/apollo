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
from typing import Literal, TextIO

import httpx

from apollo_dev import clock_adapter
from apollo_dev.cli import parser
from apollo_dev.device import (
    adb_adapter,
    android_sdk,
    emulator_adapter,
)
from apollo_dev.device import domain as device_domain
from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.live_scenes import command as live_scenes
from apollo_dev.live_scenes import domain as live_scenes_domain
from apollo_dev.live_scenes import hermes_adapter, mac_stage, practice_page, stage
from apollo_dev.llm import domain as llm_domain
from apollo_dev.llm import http_adapter as llm_http_adapter
from apollo_dev.llm import schemas as llm_schemas
from apollo_dev.mac import (
    bridge_adapter,
    scene_driver,
    stack_adapter,
    tart_guest_adapter,
    tart_machines_adapter,
    vm_files,
)
from apollo_dev.mac import domain as mac_domain
from apollo_dev.pip import cost_command as pip_cost
from apollo_dev.pip import cost_domain as pip_cost_domain
from apollo_dev.pip import (
    pictures_android_adapter,
    pictures_domain,
    pictures_files_adapter,
    pictures_mac_adapter,
)
from apollo_dev.real_voice import domain as real_voice_domain
from apollo_dev.real_voice import http_adapter as real_voice_http_adapter
from apollo_dev.real_voice import ledger_adapter as real_voice_ledger_adapter
from apollo_dev.real_voice import ssh_adapter as real_voice_ssh_adapter
from apollo_dev.skydive import domain as skydive_domain
from apollo_dev.skydive import http_adapter as skydive_http_adapter
from apollo_dev.stack import (
    compose_adapter,
    media_ports_adapter,
    pairing_adapter,
    relay_http_adapter,
)
from apollo_dev.stack import domain as stack_domain
from apollo_dev.voice import domain as voice_domain
from apollo_dev.voice import http_adapter as voice_http_adapter
from apollo_dev.voice import schemas as voice_schemas

_DEFAULT_HTTP_TIMEOUT_SECONDS = 15.0
_TART = "tart"
_EXIT_OK = 0
_EXIT_RUNTIME_ERROR = 1
_EXIT_VALIDATION_ERROR = 2

LlmClientFactory = Callable[[str], llm_domain.FakeLlmClient]
VoiceClientFactory = Callable[[str], voice_domain.FakeVoiceClient]
SkydiveClientFactory = Callable[[str], skydive_domain.FakeSkydiveClient]
DeviceControllerFactory = Callable[[], device_domain.DeviceController]
MacControllerFactory = Callable[[], mac_domain.MacController]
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


def default_app_folder() -> pathlib.Path:
    return pathlib.Path(__file__).resolve().parents[4] / "app"


def default_apk(build: Literal["debug", "release"] = "debug") -> pathlib.Path:
    outputs = default_app_folder() / "build/app/outputs"
    return outputs / f"flutter-apk/app-dev-{build}.apk"


def default_mac_app() -> pathlib.Path:
    products = default_app_folder() / "build/macos/Build/Products"
    return products / "Debug-dev" / mac_domain.DEFAULT_APP


def format_env_endpoints(endpoints: stack_domain.StackEndpoints) -> str:
    pairs = (
        ("PROJECT", endpoints.project),
        ("RELAY_PORT", str(endpoints.relay_port)),
        ("FAKE_LLM_PORT", str(endpoints.fake_llm_port)),
        ("FAKE_VOICE_PORT", str(endpoints.fake_voice_port)),
        ("RELAY_HTTP_URL", endpoints.relay_http_url),
        ("RELAY_WS_URL", endpoints.relay_ws_url),
        ("FAKE_LLM_URL", endpoints.fake_llm_url),
        ("FAKE_VOICE_URL", endpoints.fake_voice_url),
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
    fields = {
        "content": options.content,
        "reasoning_content": options.reasoning,
        "finish_reason": options.finish_reason,
        "status_code": options.status_code,
        "error_message": options.error_message,
        "chunk_size": options.chunk_size,
        "chunk_delay_ms": options.chunk_delay_ms,
    }
    return {name: value for name, value in fields.items() if value is not None}


def resolve_queue_replies(
    options: parser.LlmQueueOptions,
    stdin: TextIO,
) -> tuple[llm_domain.ScriptedReply, ...]:
    fields = _reply_fields(options)
    has_flags = bool(fields or options.tool_calls)
    sources = (options.raw_json is not None, options.file_path is not None, has_flags)
    if sum(sources) != 1:
        msg = "Provide exactly one of --json, --file or single-reply flags."
        raise parser.UsageError(msg)
    if options.raw_json is not None:
        return llm_schemas.parse_queue_payload_json(options.raw_json)
    if options.file_path is not None:
        payload = _read_queue_file(options.file_path, stdin)
        return llm_schemas.parse_queue_payload_json(payload)
    if options.tool_calls:
        fields["tool_calls"] = _decode_tool_calls(options.tool_calls)
    return (llm_schemas.parse_reply_fields(fields),)


def resolve_scripts(
    options: parser.ScriptOptions,
    stdin: TextIO,
) -> tuple[Mapping[str, object], ...]:
    has_flags = bool(options.hears) or options.refuse is not None
    sources = (options.raw_json is not None, options.file_path is not None, has_flags)
    if sum(sources) != 1:
        msg = "Provide exactly one of --json, --file or the flags for a simple script."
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


def _save(content: bytes, output: pathlib.Path) -> None:
    try:
        output.write_bytes(content)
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
    create_mac: MacControllerFactory
    create_llm: LlmClientFactory
    create_voice: VoiceClientFactory
    create_skydive: SkydiveClientFactory


class CliApp:
    def __init__(
        self,
        controllers: Controllers,
        voice_runners: VoiceRunners,
        streams: Streams,
    ) -> None:
        self._stack = controllers.stack
        self._create_device = controllers.create_device
        self._create_mac = controllers.create_mac
        self._llm_factory = controllers.create_llm
        self._voice_factory = controllers.create_voice
        self._skydive_factory = controllers.create_skydive
        self._voice_runners = voice_runners
        self._streams = streams

    def execute(self, command: parser.ParsedCommand) -> int:
        if isinstance(command, parser.StackCommand):
            code = self._execute_stack(command)
        elif isinstance(command, parser.DeviceCommand):
            code = self._execute_device(command)
        elif isinstance(command, parser.MacCommand):
            code = self._execute_mac(command)
        elif isinstance(command, parser.LiveCommand):
            code = self._execute_live(command)
        elif isinstance(command, parser.PipCommand):
            code = self._execute_pip(command)
        elif isinstance(command, parser.VoiceRealCommand):
            code = self._handle_voice_real(command)
        elif isinstance(command, parser.VoiceCasesCommand):
            code = self._handle_voice_cases(command)
        elif isinstance(command, parser.VoiceCommand):
            code = self._execute_voice(command)
        elif isinstance(command, parser.SkydiveCommand):
            code = self._execute_skydive(command)
        else:
            code = self._execute_llm(command)
        return code

    def _execute_live(self, command: parser.LiveCommand) -> int:
        if isinstance(command, parser.LiveListCommand):
            return live_scenes.list_scenes(self._streams.stdout)
        if command.mac_id is not None:
            return self._play_on_mac(command, self._create_mac().find(command.mac_id))
        with practice_page.PracticePage() as page:
            return live_scenes.play_on_android(
                self._create_device().find(command.task_id).serial,
                self._stage_ports(command.task_id, _adb_driver(), page),
                _host_load,
                command.options,
                self._streams.stdout,
            )

    def _play_on_mac(self, command: parser.LiveRunCommand, vm: str) -> int:
        task_id = command.task_id
        voice_url = self._stack.resolve_url(task_id, "fake-voice")
        clock = clock_adapter.SystemClock()
        seen_from_vm = bridge_adapter.HOST_SEEN_FROM_VM
        host = practice_page.Host(seen_from_vm, seen_from_vm)
        with practice_page.PracticePage(host) as page:
            ports = mac_stage.Ports(
                voice=self._voice_factory(voice_url),
                skydive=self._skydive_factory(voice_url),
                page=page,
                llm=self._llm_factory(self._stack.resolve_url(task_id, "fake-llm")),
                hermes=hermes_adapter.StackHermes(self._stack, task_id),
                clock=clock,
                driver=scene_driver.VmSceneDriver(
                    vm,
                    tart_guest_adapter.TartGuest(_TART, _mac_files()),
                    tart_guest_adapter.GuestScripts(_TART),
                    clock,
                ),
            )
            return live_scenes.play_on_mac(
                ports, _host_load, command.options, self._streams.stdout
            )

    def _measure_pip(self, command: parser.PipCostCommand) -> int:
        # Its trace processor would slow down every other command.
        traces = importlib.import_module("apollo_dev.pip.cost_trace_adapter")
        devices = self._create_device()
        task_id, output = command.task_id, command.output
        serial = devices.find(task_id).serial
        driver = _adb_driver()
        with practice_page.PracticePage() as page:
            ports = self._stage_ports(task_id, driver, page)
            return pip_cost.measure(
                pip_cost.Ports(
                    stage.Stage(serial, ports, output.stem, output.parent),
                    traces.PerfettoTracer(driver, serial, stage.APP),
                    lambda apk: driver.install(serial, apk, should_grant=True),
                    pip_cost.Host(os.cpu_count() or 1, _host_load),
                ),
                pip_cost.Builds(
                    debug=command.debug_apk or default_apk(),
                    release=command.release_apk or default_apk("release"),
                    before=command.before_apk,
                ),
                command.options,
                output,
                self._streams.stdout,
            )

    def _stage_ports(
        self,
        task_id: str,
        driver: adb_adapter.AdbDriver,
        page: practice_page.PracticePage,
    ) -> stage.Ports:
        voice_url = self._stack.resolve_url(task_id, "fake-voice")
        return stage.Ports(
            driver=driver,
            voice=self._voice_factory(voice_url),
            skydive=self._skydive_factory(voice_url),
            page=page,
            llm=self._llm_factory(self._stack.resolve_url(task_id, "fake-llm")),
            hermes=hermes_adapter.StackHermes(self._stack, task_id),
            clock=clock_adapter.SystemClock(),
        )

    def _execute_pip(self, command: parser.PipCommand) -> int:
        if isinstance(command, parser.PipCostCommand):
            return self._measure_pip(command)
        if isinstance(command, parser.PipCompareCostCommand):
            return pip_cost.compare(command.before, command.after, self._streams.stdout)
        folders = pictures_files_adapter.LocalPictureFolders()
        if isinstance(command, parser.PipCompareCommand):
            comparison = pictures_domain.compare(
                folders, command.first, command.second, command.tolerance
            )
            self._write_json(comparison)
            return _EXIT_OK if comparison.is_same else _EXIT_RUNTIME_ERROR
        sdk = android_sdk.locate(os.environ, pathlib.Path.home())
        if isinstance(command, parser.PipDrawMacCommand):
            mac_artist = pictures_mac_adapter.MacArtist(sdk, default_app_folder())
            mac_artist.draw(command.output)
            pictures = len(folders.read_list(command.output))
            return self._write_json(
                {"output": str(command.output), "pictures": pictures}
            )
        device = self._create_device().find(command.task_id)
        artist = pictures_android_adapter.EmulatorArtist(
            sdk, adb_adapter.AdbDriver(sdk.adb), default_app_folder()
        )
        artist.draw(device.serial, command.output)
        return self._write_json(
            {
                "task_id": command.task_id,
                "serial": device.serial,
                "output": str(command.output),
                "pictures": len(folders.read_list(command.output)),
            }
        )

    def _execute_stack(self, command: parser.StackCommand) -> int:
        if isinstance(command, parser.StackUpCommand):
            endpoints = self._stack.up(command.task_id)
            return self._write_stack(command.output_format, endpoints, endpoints)
        if isinstance(command, parser.StackInfoCommand):
            info = self._stack.info(command.task_id)
            return self._write_stack(command.output_format, info.endpoints, info)
        if isinstance(command, parser.StackHealthCommand):
            return self._write_json(self._stack.health(command.task_id))
        if isinstance(command, parser.StackLogsCommand):
            return self._stack.logs(command.task_id, command.service, command.tail)
        if isinstance(command, parser.StackExecHermesCommand):
            return self._stack.exec_hermes(command.task_id, command.command)
        return self._write_json(self._stack.down(command.task_id))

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
        return self._write_json(result)

    def _execute_mac(self, command: parser.MacCommand) -> int:
        macs = self._create_mac()
        task_id = command.task_id
        match command:
            case parser.MacUpCommand():
                result = macs.up(task_id)
            case parser.MacInstallCommand(app=app, should_grant=should_grant):
                result = macs.install(
                    task_id,
                    default_mac_app() if app is None else app,
                    should_grant=should_grant,
                )
            case parser.MacRunCommand(start=start):
                result = macs.run(task_id, start)
            case parser.MacPairCommand(app=app, stack_id=stack_id):
                result = macs.pair(task_id, app, stack_id)
            case parser.MacSoundCommand(file=file):
                result = macs.sound(task_id, file)
            case parser.MacShotCommand(output=output):
                result = macs.shot(task_id, output)
            case parser.MacRecordCommand(output=output, seconds=seconds):
                result = macs.record(task_id, output, seconds)
            case parser.MacCostCommand(folder=folder, app=app, options=options):
                result = macs.measure_cost(task_id, app, options, folder)
            case parser.MacDownCommand():
                result = macs.down(task_id)
            case _:
                return self._use_mac_screen(macs, command)
        return self._write_json(result)

    def _use_mac_screen(
        self, macs: mac_domain.MacController, command: parser.MacScreenCommand
    ) -> int:
        task_id = command.task_id
        match command:
            case parser.MacPressCommand(shortcut=shortcut):
                result = macs.press(task_id, shortcut)
            case parser.MacClickCommand(click=click):
                result = macs.click(task_id, click)
            case parser.MacDragCommand(drag=drag):
                result = macs.drag(task_id, drag)
            case parser.MacWindowsCommand():
                result = macs.windows(task_id)
        return self._write_json(result)

    def _execute_llm(self, command: parser.LlmCommand) -> int:
        if isinstance(command, parser.LlmQueueCommand):
            replies = resolve_queue_replies(command.options, self._streams.stdin)
            client = self._resolve_llm_client(command.target)
            return self._write_json(client.queue_replies(replies))

        client = self._resolve_llm_client(command.target)
        if isinstance(command, parser.LlmHealthCommand):
            return self._write_json(client.health())
        if isinstance(command, parser.LlmModelsCommand):
            return self._write_json({"models": client.models()})
        if isinstance(command, parser.LlmRequestsCommand):
            return self._write_json({"requests": client.recorded_requests()})
        return self._write_json(client.reset())

    def _queue_voice(
        self, command: parser.VoiceQueueCommand | parser.VoiceCheckCommand
    ) -> int:
        if isinstance(command, parser.VoiceCheckCommand):
            client = self._resolve_voice_client(command.target)
            return self._write_json(client.queue_check(command.check))
        scripts = resolve_scripts(command.options, self._streams.stdin)
        client = self._resolve_voice_client(command.target)
        return self._write_json(client.queue_scripts(scripts))

    def _execute_voice(self, command: parser.VoiceCommand) -> int:
        if isinstance(command, parser.VoiceQueueCommand | parser.VoiceCheckCommand):
            return self._queue_voice(command)
        client = self._resolve_voice_client(command.target)
        payload: object
        match command:
            case parser.VoiceHealthCommand():
                payload = client.health()
            case parser.VoiceAllowanceCommand():
                allowance = voice_domain.Allowance(
                    command.used_percent, command.resets_at
                )
                payload = client.set_allowance(allowance)
            case parser.VoiceResetCommand():
                payload = client.reset()
            case parser.VoiceCueCommand():
                payload = client.cue()
            case parser.VoiceChecksCommand():
                payload = {"checks": client.checks()}
            case parser.VoiceCallsCommand():
                payload = {"calls": [call.summarize() for call in client.calls()]}
            case parser.VoiceInspectCommand():
                payload = voice_domain.choose_call(client.calls(), command.call_id)
            case parser.VoiceAudioCommand():
                call = voice_domain.choose_call(client.calls(), command.call_id)
                _save(client.audio(call.id), command.output)
                payload = {"call_id": call.id, "output": str(command.output)}
        return self._write_json(payload)

    def _execute_skydive(self, command: parser.SkydiveCommand) -> int:
        client = self._skydive_factory(self._resolve_url(command.target, "fake-voice"))
        payload: object
        match command:
            case parser.SkydiveQueueCommand(options=options):
                scripts = resolve_scripts(options, self._streams.stdin)
                payload = client.queue_scripts(scripts)
            case parser.SkydiveCueCommand():
                payload = client.cue()
            case parser.SkydiveResetCommand():
                payload = client.reset()
            case parser.SkydiveSessionsCommand():
                sessions = client.sessions()
                payload = {"sessions": [session.summarize() for session in sessions]}
            case parser.SkydiveInspectCommand(session_id=session_id):
                payload = skydive_domain.choose_session(client.sessions(), session_id)
            case parser.SkydivePictureCommand(session_id=session_id, output=output):
                session = skydive_domain.choose_session(client.sessions(), session_id)
                _save(client.latest_picture(session.id), output)
                payload = {"session_id": session.id, "output": str(output)}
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

    def _write_stack(
        self,
        output_format: parser.OutputFormat,
        endpoints: stack_domain.StackEndpoints,
        payload: object,
    ) -> int:
        if output_format == "env":
            self._streams.stdout.write(format_env_endpoints(endpoints) + "\n")
            return _EXIT_OK
        return self._write_json(payload)

    def _resolve_llm_client(
        self,
        target: parser.ServiceTarget,
    ) -> llm_domain.FakeLlmClient:
        return self._llm_factory(self._resolve_url(target, "fake-llm"))

    def _resolve_voice_client(
        self,
        target: parser.ServiceTarget,
    ) -> voice_domain.FakeVoiceClient:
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
        text = json.dumps(payload, indent=2, default=dataclasses.asdict)
        self._streams.stdout.write(text + "\n")
        return _EXIT_OK


def _adb_driver() -> adb_adapter.AdbDriver:
    return adb_adapter.AdbDriver(
        android_sdk.locate(os.environ, pathlib.Path.home()).adb
    )


def _host_load() -> float:
    return os.getloadavg()[0]


def _device_controller(
    stack: stack_domain.StackController,
) -> device_domain.DeviceController:
    # gRPC would slow down every other command.
    clipboard = importlib.import_module("apollo_dev.device.grpc_clipboard_adapter")
    sdk = android_sdk.locate(os.environ, pathlib.Path.home())
    return device_domain.DeviceController(
        device_domain.DevicePorts(
            emulators=emulator_adapter.LocalEmulators(sdk),
            driver=adb_adapter.AdbDriver(sdk.adb),
            clipboard=clipboard.EmulatorClipboard(sdk),
            pairing=pairing_adapter.StackPairingHost(
                stack, emulator_adapter.HOST_SEEN_FROM_EMULATOR
            ),
            clock=clock_adapter.SystemClock(),
        )
    )


def _mac_files() -> vm_files.VmFiles:
    return vm_files.VmFiles(pathlib.Path.home() / "Library/Caches/apollo-dev/mac")


def _mac_controller(
    stack: stack_domain.StackController, err: TextIO
) -> mac_domain.MacController:
    files = _mac_files()
    return mac_domain.MacController(
        mac_domain.MacPorts(
            machines=tart_machines_adapter.TartMachines(_TART, files),
            guest=tart_guest_adapter.TartGuest(_TART, files),
            bridges=bridge_adapter.ProcessBridges(files),
            stack=stack_adapter.VmStack(stack, bridge_adapter.HOST_SEEN_FROM_VM),
            clock=clock_adapter.SystemClock(),
            report=lambda line: print(line, file=err, flush=True),
        )
    )


def _voice_runners(out: TextIO, err: TextIO) -> VoiceRunners:
    def real_calls(
        login_host: real_voice_domain.LoginHost, limits: real_voice_domain.Limits
    ) -> real_voice_domain.RealCalls:
        return real_voice_domain.RealCalls(
            real_voice_ssh_adapter.SshChatGpt(login_host),
            limits,
            real_voice_ledger_adapter.FilePilotLedger(
                pathlib.Path(parser.PILOT_LEDGER).expanduser()
            ),
            clock=clock_adapter.SystemClock(),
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

        def create_llm_client(base_url: str) -> llm_domain.FakeLlmClient:
            return llm_http_adapter.HttpFakeLlmClient(base_url, http_client)

        def create_voice_client(base_url: str) -> voice_domain.FakeVoiceClient:
            return voice_http_adapter.HttpFakeVoiceClient(base_url, http_client)

        def create_skydive_client(base_url: str) -> skydive_domain.FakeSkydiveClient:
            return skydive_http_adapter.HttpFakeSkydiveClient(base_url, http_client)

        app = CliApp(
            controllers=Controllers(
                stack=stack_controller,
                create_device=lambda: _device_controller(stack_controller),
                create_mac=lambda: _mac_controller(stack_controller, err_stream),
                create_llm=create_llm_client,
                create_voice=create_voice_client,
                create_skydive=create_skydive_client,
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
            pictures_domain.PicturesError,
            pip_cost_domain.NotComparableError,
        ) as error:
            err_stream.write(f"error: {error}\n")
            return _EXIT_VALIDATION_ERROR
        except (
            stack_domain.CommandFailedError,
            stack_domain.EndpointResolutionError,
            stack_domain.HealthCheckError,
            device_domain.DeviceError,
            mac_domain.MacError,
            pictures_domain.ArtistError,
            fakes_domain.TransportError,
            voice_domain.UnknownCallError,
            skydive_domain.UnknownSessionError,
            live_scenes_domain.SceneFailedError,
        ) as error:
            err_stream.write(f"error: {error}\n")
            return _EXIT_RUNTIME_ERROR
