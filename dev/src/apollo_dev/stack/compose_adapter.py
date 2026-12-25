from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from typing import TYPE_CHECKING, TextIO

import pydantic

from apollo_dev.stack import domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Mapping

_MAX_PORT = 65535
_MEDIA_PORTS_VARIABLE = "APOLLO_FAKE_VOICE_MEDIA_PORTS"
_EXEC_AS_HERMES = ("exec", "-T", "-u", "hermes", "hermes")


class _PublisherDto(pydantic.BaseModel):
    published_port: int = pydantic.Field(alias="PublishedPort")
    protocol: str = pydantic.Field(alias="Protocol")


class _ComposePsRowDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="ignore")

    service: str = pydantic.Field(alias="Service")
    name: str = pydantic.Field(alias="Name")
    state: str = pydantic.Field(alias="State")
    health: str = pydantic.Field(default="", alias="Health")
    publishers: tuple[_PublisherDto, ...] | None = pydantic.Field(
        default=None,
        alias="Publishers",
    )


def parse_port_mapping(raw_output: str) -> domain.HostPort:
    lines = [line.strip() for line in raw_output.splitlines() if line.strip()]
    if not lines:
        msg = "Docker Compose did not return a published host port."
        raise domain.EndpointResolutionError(msg)

    host_part, _, port_part = lines[0].rpartition(":")
    if not host_part:
        msg = f"Unexpected docker compose port output: {lines[0]!r}"
        raise domain.EndpointResolutionError(msg)

    try:
        port = int(port_part)
    except ValueError as error:
        msg = f"Invalid published port {port_part!r} in {lines[0]!r}."
        raise domain.EndpointResolutionError(msg) from error

    if not 1 <= port <= _MAX_PORT:
        msg = f"Published port out of range: {port}."
        raise domain.EndpointResolutionError(msg)

    cleaned_host = host_part.removeprefix("[").removesuffix("]")
    return domain.HostPort(host=cleaned_host, port=port)


def _decode_ps_entries(raw_output: str) -> list[Mapping[str, object]]:
    stripped = raw_output.strip()
    if stripped.startswith("["):
        parsed: object = json.loads(stripped)
        if not isinstance(parsed, list):
            msg = "Expected a JSON list from docker compose ps."
            raise domain.CommandFailedError(msg)
        return [
            {str(key): value for key, value in item.items()}
            for item in parsed
            if isinstance(item, dict)
        ]

    entries: list[Mapping[str, object]] = []
    for line in stripped.splitlines():
        item: object = json.loads(line)
        if not isinstance(item, dict):
            msg = f"Expected a JSON object line from docker compose ps, got {line!r}."
            raise domain.CommandFailedError(msg)
        entries.append({str(key): value for key, value in item.items()})
    return entries


def _parse_ps_rows(raw_output: str) -> list[_ComposePsRowDto]:
    try:
        entries = _decode_ps_entries(raw_output)
    except json.JSONDecodeError as error:
        msg = f"Failed to parse docker compose ps JSON output: {error}"
        raise domain.CommandFailedError(msg) from error

    rows: list[_ComposePsRowDto] = []
    for entry in entries:
        try:
            rows.append(_ComposePsRowDto.model_validate(entry))
        except pydantic.ValidationError as error:
            msg = f"Unexpected docker compose ps row schema: {error}"
            raise domain.CommandFailedError(msg) from error
    return rows


def parse_compose_ps_output(raw_output: str) -> tuple[domain.ServiceStatus, ...]:
    return tuple(
        domain.ServiceStatus(
            service=row.service,
            name=row.name,
            state=row.state,
            health=row.health,
        )
        for row in _parse_ps_rows(raw_output)
    )


def parse_media_ports(raw_output: str) -> range | None:
    ports: list[int] = []
    for row in _parse_ps_rows(raw_output):
        if row.service == "fake-voice":
            ports.extend(
                publisher.published_port
                for publisher in row.publishers or ()
                if publisher.protocol == "udp" and publisher.published_port
            )
    return range(min(ports), max(ports) + 1) if ports else None


class DockerComposeAdapter:
    def __init__(
        self,
        compose_file: pathlib.Path,
        docker_binary: str | None = None,
        stderr: TextIO | None = None,
    ) -> None:
        self._compose_file = compose_file
        self._docker_binary = docker_binary
        self._stderr = sys.stderr if stderr is None else stderr

    def up(self, project: str, media_ports: range) -> None:
        self._run_streaming_to_stderr(
            project,
            ("up", "-d", "--build", "--wait"),
            {_MEDIA_PORTS_VARIABLE: f"{media_ports[0]}-{media_ports[-1]}"},
        )

    def media_ports(self, project: str) -> range | None:
        return parse_media_ports(self._list_containers(project))

    def down(self, project: str) -> None:
        self._run_streaming_to_stderr(
            project,
            ("down", "-v", "--remove-orphans", "--rmi", "local"),
        )

    def resolve_port(
        self,
        project: str,
        service: domain.ServiceName,
        container_port: int,
    ) -> domain.HostPort:
        completed = self._run_captured(
            project,
            ("port", service, str(container_port)),
        )
        if completed.returncode != 0:
            detail = completed.stderr.strip() or completed.stdout.strip()
            msg = (
                f"Failed to resolve port {container_port} for service {service!r} "
                f"in project {project!r}: {detail}"
            )
            raise domain.EndpointResolutionError(msg)
        return parse_port_mapping(completed.stdout)

    def list_services(self, project: str) -> tuple[domain.ServiceStatus, ...]:
        return parse_compose_ps_output(self._list_containers(project))

    def _list_containers(self, project: str) -> str:
        completed = self._run_captured(project, ("ps", "--format", "json"))
        if completed.returncode != 0:
            detail = completed.stderr.strip() or completed.stdout.strip()
            msg = f"docker compose ps failed for project {project!r}: {detail}"
            raise domain.CommandFailedError(msg)
        return completed.stdout

    def logs(
        self,
        project: str,
        service: domain.ServiceName | None,
        tail: int,
    ) -> int:
        args: list[str] = ["logs", f"--tail={tail}"]
        if service is not None:
            args.append(service)
        return self._run_passthrough(project, tuple(args))

    def exec_hermes(self, project: str, command: tuple[str, ...]) -> int:
        return self._run_passthrough(project, (*_EXEC_AS_HERMES, *command))

    def read_hermes(self, project: str, command: tuple[str, ...]) -> str:
        completed = self._run_captured(project, (*_EXEC_AS_HERMES, *command))
        if completed.returncode != 0:
            detail = completed.stderr.strip() or completed.stdout.strip()
            msg = f"{' '.join(command)} failed in project {project!r}: {detail}"
            raise domain.CommandFailedError(msg)
        return completed.stdout

    def _resolve_docker_binary(self) -> str:
        if self._docker_binary is not None:
            return self._docker_binary
        resolved = shutil.which("docker")
        if resolved is None:
            msg = "Docker CLI ('docker') was not found on PATH."
            raise domain.CommandFailedError(msg)
        return resolved

    def _compose_argv(self, project: str, args: tuple[str, ...]) -> list[str]:
        return [
            self._resolve_docker_binary(),
            "compose",
            "-p",
            project,
            "-f",
            str(self._compose_file),
            *args,
        ]

    def _run_docker(
        self,
        argv: list[str],
        *,
        capture_output: bool = False,
        stdout: TextIO | None = None,
        stderr: TextIO | None = None,
        settings: Mapping[str, str] | None = None,
    ) -> subprocess.CompletedProcess[str]:
        return subprocess.run(  # noqa: S603 -- validated docker compose args
            argv,
            check=False,
            capture_output=capture_output,
            stdout=stdout,
            stderr=stderr,
            text=True,
            env=None if settings is None else {**os.environ, **settings},
        )

    def _run_captured(
        self,
        project: str,
        args: tuple[str, ...],
    ) -> subprocess.CompletedProcess[str]:
        return self._run_docker(self._compose_argv(project, args), capture_output=True)

    def _run_streaming_to_stderr(
        self,
        project: str,
        args: tuple[str, ...],
        settings: Mapping[str, str] | None = None,
    ) -> None:
        completed = self._run_docker(
            self._compose_argv(project, args),
            stdout=self._stderr,
            stderr=self._stderr,
            settings=settings,
        )
        if completed.returncode != 0:
            msg = (
                f"docker compose {' '.join(args)} failed for project {project!r} "
                f"with exit code {completed.returncode}."
            )
            raise domain.CommandFailedError(msg)

    def _run_passthrough(self, project: str, args: tuple[str, ...]) -> int:
        completed = self._run_docker(self._compose_argv(project, args))
        return completed.returncode
