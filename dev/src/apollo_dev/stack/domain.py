from __future__ import annotations

import dataclasses
import re
from typing import Literal, Protocol

PROJECT_PREFIX = "apollo-"
RELAY_CONTAINER_PORT = 8080
FAKE_LLM_CONTAINER_PORT = 8000
FAKE_VOICE_CONTAINER_PORT = 8000
LOOPBACK = "127.0.0.1"

ServiceName = Literal["relay", "hermes", "fake-llm", "fake-voice"]
VALID_SERVICES: tuple[ServiceName, ...] = (
    "relay",
    "hermes",
    "fake-llm",
    "fake-voice",
)
DEFAULT_LOG_TAIL = 200

_TASK_ID_PATTERN = re.compile(r"^[a-z0-9][a-z0-9_-]{0,47}$")


class InvalidTaskIdError(ValueError):
    pass


class InvalidArgumentError(ValueError):
    pass


class CommandFailedError(RuntimeError):
    pass


class EndpointResolutionError(RuntimeError):
    pass


class HealthCheckError(RuntimeError):
    pass


def validate_task_id(task_id: str) -> str:
    if not _TASK_ID_PATTERN.fullmatch(task_id):
        msg = (
            f"Invalid task-id {task_id!r}: use lowercase letters, digits, '-' or '_' "
            "(1 to 48 chars, starting with a letter or digit)."
        )
        raise InvalidTaskIdError(msg)
    return task_id


def project_name(task_id: str) -> str:
    return f"{PROJECT_PREFIX}{validate_task_id(task_id)}"


@dataclasses.dataclass(frozen=True)
class HostPort:
    host: str
    port: int


@dataclasses.dataclass(frozen=True)
class StackEndpoints:
    task_id: str
    project: str
    relay_port: int
    fake_llm_port: int
    fake_voice_port: int
    relay_http_url: str
    relay_ws_url: str
    fake_llm_url: str
    fake_voice_url: str
    android_adb_reverse: str


@dataclasses.dataclass(frozen=True)
class ServiceStatus:
    service: str
    name: str
    state: str
    health: str


@dataclasses.dataclass(frozen=True)
class StackInfo:
    endpoints: StackEndpoints
    services: tuple[ServiceStatus, ...]


@dataclasses.dataclass(frozen=True)
class RelayHealth:
    status: str
    service: str


@dataclasses.dataclass(frozen=True)
class LlmHealthSummary:
    status: str
    model: str


@dataclasses.dataclass(frozen=True)
class VoiceHealthSummary:
    status: str


@dataclasses.dataclass(frozen=True)
class StackHealth:
    task_id: str
    project: str
    relay: RelayHealth
    llm: LlmHealthSummary
    voice: VoiceHealthSummary


@dataclasses.dataclass(frozen=True)
class TeardownResult:
    task_id: str
    project: str
    status: str


def build_endpoints(
    task_id: str,
    relay: HostPort,
    fake_llm: HostPort,
    fake_voice: HostPort,
) -> StackEndpoints:
    validated_task_id = validate_task_id(task_id)
    relay_addr = f"{relay.host}:{relay.port}"
    fake_llm_addr = f"{fake_llm.host}:{fake_llm.port}"
    fake_voice_addr = f"{fake_voice.host}:{fake_voice.port}"
    return StackEndpoints(
        task_id=validated_task_id,
        project=f"{PROJECT_PREFIX}{validated_task_id}",
        relay_port=relay.port,
        fake_llm_port=fake_llm.port,
        fake_voice_port=fake_voice.port,
        relay_http_url=f"http://{relay_addr}",
        relay_ws_url=f"ws://{relay_addr}",
        fake_llm_url=f"http://{fake_llm_addr}",
        fake_voice_url=f"http://{fake_voice_addr}",
        android_adb_reverse=f"adb reverse tcp:{relay.port} tcp:{relay.port}",
    )


class ComposeRunner(Protocol):
    def up(self, project: str, media_ports: range) -> None: ...

    def media_ports(self, project: str) -> range | None: ...

    def down(self, project: str) -> None: ...

    def resolve_port(
        self,
        project: str,
        service: ServiceName,
        container_port: int,
    ) -> HostPort: ...

    def list_services(self, project: str) -> tuple[ServiceStatus, ...]: ...

    def logs(
        self,
        project: str,
        service: ServiceName | None,
        tail: int,
    ) -> int: ...

    def exec_hermes(self, project: str, command: tuple[str, ...]) -> int: ...


class RelayHealthChecker(Protocol):
    def check_health(self, relay_http_url: str) -> RelayHealth: ...


class LlmHealthChecker(Protocol):
    def check_health(self, fake_llm_url: str) -> LlmHealthSummary: ...


class VoiceHealthChecker(Protocol):
    def check_health(self, fake_voice_url: str) -> VoiceHealthSummary: ...


class MediaPortPicker(Protocol):
    def pick(self, project: str) -> range: ...


class StackController:
    def __init__(
        self,
        compose: ComposeRunner,
        relay_health: RelayHealthChecker,
        llm_health: LlmHealthChecker,
        voice_health: VoiceHealthChecker,
        media_ports: MediaPortPicker,
    ) -> None:
        self._compose = compose
        self._relay_health = relay_health
        self._llm_health = llm_health
        self._voice_health = voice_health
        self._media_ports = media_ports

    def up(self, task_id: str) -> StackEndpoints:
        validated_task_id = validate_task_id(task_id)
        project = f"{PROJECT_PREFIX}{validated_task_id}"
        media_ports = self._compose.media_ports(project)
        if media_ports is None:
            media_ports = self._media_ports.pick(project)
        self._compose.up(project, media_ports)
        return self._endpoints_for(validated_task_id, project)

    def resolve_endpoints(self, task_id: str) -> StackEndpoints:
        validated_task_id = validate_task_id(task_id)
        project = f"{PROJECT_PREFIX}{validated_task_id}"
        return self._endpoints_for(validated_task_id, project)

    def info(self, task_id: str) -> StackInfo:
        validated_task_id = validate_task_id(task_id)
        project = f"{PROJECT_PREFIX}{validated_task_id}"
        endpoints = self._endpoints_for(validated_task_id, project)
        services = self._compose.list_services(project)
        return StackInfo(endpoints=endpoints, services=services)

    def health(self, task_id: str) -> StackHealth:
        validated_task_id = validate_task_id(task_id)
        project = f"{PROJECT_PREFIX}{validated_task_id}"
        endpoints = self._endpoints_for(validated_task_id, project)
        relay = self._relay_health.check_health(endpoints.relay_http_url)
        llm = self._llm_health.check_health(endpoints.fake_llm_url)
        voice = self._voice_health.check_health(endpoints.fake_voice_url)
        return StackHealth(
            task_id=validated_task_id,
            project=project,
            relay=relay,
            llm=llm,
            voice=voice,
        )

    def logs(
        self,
        task_id: str,
        service: ServiceName | None = None,
        tail: int = DEFAULT_LOG_TAIL,
    ) -> int:
        if tail < 1:
            msg = f"Log tail count must be at least 1, got {tail}."
            raise InvalidArgumentError(msg)
        project = project_name(task_id)
        return self._compose.logs(project, service, tail)

    def exec_hermes(self, task_id: str, command: tuple[str, ...]) -> int:
        if not command:
            msg = "exec-hermes requires a command to run inside the Hermes container."
            raise InvalidArgumentError(msg)
        project = project_name(task_id)
        return self._compose.exec_hermes(project, command)

    def down(self, task_id: str) -> TeardownResult:
        validated_task_id = validate_task_id(task_id)
        project = f"{PROJECT_PREFIX}{validated_task_id}"
        self._compose.down(project)
        return TeardownResult(
            task_id=validated_task_id,
            project=project,
            status="down",
        )

    def _endpoints_for(self, task_id: str, project: str) -> StackEndpoints:
        relay = self._compose.resolve_port(project, "relay", RELAY_CONTAINER_PORT)
        fake_llm = self._compose.resolve_port(
            project,
            "fake-llm",
            FAKE_LLM_CONTAINER_PORT,
        )
        fake_voice = self._compose.resolve_port(
            project,
            "fake-voice",
            FAKE_VOICE_CONTAINER_PORT,
        )
        return build_endpoints(task_id, relay, fake_llm, fake_voice)
