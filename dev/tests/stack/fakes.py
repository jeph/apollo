from __future__ import annotations

from apollo_dev.stack import domain


def _running(service: str) -> domain.ServiceStatus:
    return domain.ServiceStatus(
        service=service,
        name=f"apollo-smoke-{service}-1",
        state="running",
        health="healthy",
    )


SERVICES = tuple(map(_running, domain.VALID_SERVICES))


class FakeComposeRunner:
    def __init__(
        self,
        ports: dict[tuple[str, str, int], domain.HostPort] | None = None,
        logs_exit_code: int = 0,
        exec_exit_code: int = 0,
        media_ports: range | None = None,
    ) -> None:
        self._media_ports = media_ports
        self._ports = {} if ports is None else ports
        self._logs_exit_code = logs_exit_code
        self._exec_exit_code = exec_exit_code
        self.calls: list[tuple[object, ...]] = []

    def up(self, project: str, media_ports: range) -> None:
        self.calls.append(("up", project, media_ports))

    def media_ports(self, project: str) -> range | None:
        self.calls.append(("media_ports", project))
        return self._media_ports

    def down(self, project: str) -> None:
        self.calls.append(("down", project))

    def resolve_port(
        self,
        project: str,
        service: domain.ServiceName,
        container_port: int,
    ) -> domain.HostPort:
        self.calls.append(("resolve_port", project, service, container_port))
        return self._ports[(project, service, container_port)]

    def list_services(self, project: str) -> tuple[domain.ServiceStatus, ...]:
        self.calls.append(("list_services", project))
        return SERVICES

    def logs(
        self,
        project: str,
        service: domain.ServiceName | None,
        tail: int,
    ) -> int:
        self.calls.append(("logs", project, service, tail))
        return self._logs_exit_code

    def exec_hermes(self, project: str, command: tuple[str, ...]) -> int:
        self.calls.append(("exec_hermes", project, command))
        return self._exec_exit_code

    def read_hermes(self, project: str, command: tuple[str, ...]) -> str:
        self.calls.append(("read_hermes", project, command))
        return ""


class FakeRelayHealthChecker:
    def __init__(self, result: domain.RelayHealth) -> None:
        self._result = result
        self.checked_urls: list[str] = []

    def check_health(self, relay_http_url: str) -> domain.RelayHealth:
        self.checked_urls.append(relay_http_url)
        return self._result


class FakeLlmHealthChecker:
    def __init__(self, result: domain.LlmHealthSummary) -> None:
        self._result = result
        self.checked_urls: list[str] = []

    def check_health(self, fake_llm_url: str) -> domain.LlmHealthSummary:
        self.checked_urls.append(fake_llm_url)
        return self._result


class FakeVoiceHealthChecker:
    def __init__(self) -> None:
        self.checked_urls: list[str] = []

    def check_health(self, fake_voice_url: str) -> domain.VoiceHealthSummary:
        self.checked_urls.append(fake_voice_url)
        return domain.VoiceHealthSummary(status="ok")


class FakeMediaPortPicker:
    def pick(self, project: str) -> range:
        del project
        return range(40_120, 40_130)


def default_ports(project: str) -> dict[tuple[str, str, int], domain.HostPort]:
    return {
        (project, "relay", 8080): domain.HostPort(host="127.0.0.1", port=32779),
        (project, "fake-llm", 8000): domain.HostPort(host="127.0.0.1", port=32778),
        (project, "fake-voice", 8000): domain.HostPort(host="127.0.0.1", port=32777),
    }


def make_controller(
    compose: FakeComposeRunner,
) -> tuple[
    domain.StackController,
    FakeRelayHealthChecker,
    FakeLlmHealthChecker,
    FakeVoiceHealthChecker,
]:
    relay_checker = FakeRelayHealthChecker(
        domain.RelayHealth(status="ok", service="apollo-relay"),
    )
    llm_checker = FakeLlmHealthChecker(
        domain.LlmHealthSummary(status="ok", model="fake-gpt"),
    )
    voice_checker = FakeVoiceHealthChecker()
    controller = domain.StackController(
        compose=compose,
        relay_health=relay_checker,
        llm_health=llm_checker,
        voice_health=voice_checker,
        media_ports=FakeMediaPortPicker(),
    )
    return controller, relay_checker, llm_checker, voice_checker
