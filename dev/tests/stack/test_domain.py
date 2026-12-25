from __future__ import annotations

import pytest

from apollo_dev.stack import domain


def _running(service: str) -> domain.ServiceStatus:
    return domain.ServiceStatus(
        service=service,
        name=f"apollo-smoke-{service}-1",
        state="running",
        health="healthy",
    )


_SERVICES = tuple(map(_running, domain.VALID_SERVICES))


class FakeComposeRunner:
    def __init__(
        self,
        ports: dict[tuple[str, str, int], domain.HostPort] | None = None,
        services: tuple[domain.ServiceStatus, ...] = _SERVICES,
        logs_exit_code: int = 0,
        exec_exit_code: int = 0,
        media_ports: range | None = None,
    ) -> None:
        self._media_ports = media_ports
        self._ports = {} if ports is None else ports
        self._services = services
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
        return self._services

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


def _default_ports(project: str) -> dict[tuple[str, str, int], domain.HostPort]:
    return {
        (project, "relay", 8080): domain.HostPort(host="127.0.0.1", port=32779),
        (project, "fake-llm", 8000): domain.HostPort(host="127.0.0.1", port=32778),
        (project, "fake-voice", 8000): domain.HostPort(host="127.0.0.1", port=32777),
    }


def _make_controller(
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


class TestTaskIdValidation:
    def test_should_accept_valid_task_id_and_prefix_project_name(self) -> None:
        assert domain.project_name("task_01-alpha") == "apollo-task_01-alpha"

    @pytest.mark.parametrize(
        "bad_task_id",
        ["", "Upper", "-leading", "_leading", "has space", "a" * 49, "a.b"],
    )
    def test_should_reject_invalid_task_ids(self, bad_task_id: str) -> None:
        with pytest.raises(domain.InvalidTaskIdError):
            domain.validate_task_id(bad_task_id)


class TestStackController:
    def test_should_start_stack_and_return_resolved_endpoints(self) -> None:
        compose = FakeComposeRunner(ports=_default_ports("apollo-smoke"))
        controller, _, _, _ = _make_controller(compose)
        expected = domain.StackEndpoints(
            task_id="smoke",
            project="apollo-smoke",
            relay_port=32779,
            fake_llm_port=32778,
            fake_voice_port=32777,
            relay_http_url="http://127.0.0.1:32779",
            relay_ws_url="ws://127.0.0.1:32779",
            fake_llm_url="http://127.0.0.1:32778",
            fake_voice_url="http://127.0.0.1:32777",
            android_adb_reverse="adb reverse tcp:32779 tcp:32779",
        )

        actual = controller.up("smoke")

        assert actual == expected
        assert compose.calls == [
            ("media_ports", "apollo-smoke"),
            ("up", "apollo-smoke", range(40_120, 40_130)),
            ("list_services", "apollo-smoke"),
            ("resolve_port", "apollo-smoke", "relay", 8080),
            ("resolve_port", "apollo-smoke", "fake-llm", 8000),
            ("resolve_port", "apollo-smoke", "fake-voice", 8000),
        ]

    def test_should_keep_the_media_ports_of_a_running_stack(self) -> None:
        running = range(40_500, 40_510)
        compose = FakeComposeRunner(
            ports=_default_ports("apollo-smoke"), media_ports=running
        )
        controller, _, _, _ = _make_controller(compose)

        controller.up("smoke")

        assert ("up", "apollo-smoke", running) in compose.calls

    def test_should_return_endpoints_and_service_statuses_for_info(self) -> None:
        compose = FakeComposeRunner(ports=_default_ports("apollo-smoke"))
        controller, _, _, _ = _make_controller(compose)
        expected = domain.StackInfo(
            endpoints=domain.StackEndpoints(
                task_id="smoke",
                project="apollo-smoke",
                relay_port=32779,
                fake_llm_port=32778,
                fake_voice_port=32777,
                relay_http_url="http://127.0.0.1:32779",
                relay_ws_url="ws://127.0.0.1:32779",
                fake_llm_url="http://127.0.0.1:32778",
                fake_voice_url="http://127.0.0.1:32777",
                android_adb_reverse="adb reverse tcp:32779 tcp:32779",
            ),
            services=_SERVICES,
        )

        actual = controller.info("smoke")

        assert actual == expected

    def test_should_check_the_health_of_every_service(self) -> None:
        compose = FakeComposeRunner(ports=_default_ports("apollo-smoke"))
        controller, relay_checker, llm_checker, voice_checker = _make_controller(
            compose
        )
        expected = domain.StackHealth(
            task_id="smoke",
            project="apollo-smoke",
            relay=domain.RelayHealth(status="ok", service="apollo-relay"),
            llm=domain.LlmHealthSummary(status="ok", model="fake-gpt"),
            voice=domain.VoiceHealthSummary(status="ok"),
        )

        actual = controller.health("smoke")

        assert actual == expected
        assert relay_checker.checked_urls == ["http://127.0.0.1:32779"]
        assert llm_checker.checked_urls == ["http://127.0.0.1:32778"]
        assert voice_checker.checked_urls == ["http://127.0.0.1:32777"]

    def test_should_say_that_an_older_stack_runs_without_a_voice(self) -> None:
        compose = FakeComposeRunner(
            ports=_default_ports("apollo-smoke"),
            services=(_running("relay"), _running("fake-llm")),
        )
        controller, _, _, voice_checker = _make_controller(compose)

        endpoints = controller.info("smoke").endpoints
        health = controller.health("smoke")

        assert (endpoints.fake_voice_port, endpoints.fake_voice_url) == (None, None)
        assert endpoints.fake_llm_url == "http://127.0.0.1:32778"
        assert health.voice == domain.VoiceHealthSummary(status="not running")
        assert voice_checker.checked_urls == []

    def test_should_only_look_up_the_service_that_is_asked_for(self) -> None:
        compose = FakeComposeRunner(ports=_default_ports("apollo-smoke"))
        controller, _, _, _ = _make_controller(compose)

        url = controller.resolve_url("smoke", "fake-llm")

        assert url == "http://127.0.0.1:32778"
        assert compose.calls == [("resolve_port", "apollo-smoke", "fake-llm", 8000)]

    def test_should_forward_logs_and_reject_non_positive_tail(self) -> None:
        compose = FakeComposeRunner(logs_exit_code=0)
        controller, _, _, _ = _make_controller(compose)

        assert controller.logs("smoke", service="hermes", tail=50) == 0
        assert compose.calls == [("logs", "apollo-smoke", "hermes", 50)]

        with pytest.raises(domain.InvalidArgumentError):
            controller.logs("smoke", tail=0)

    def test_should_forward_exec_hermes_and_reject_empty_command(self) -> None:
        compose = FakeComposeRunner(exec_exit_code=7)
        controller, _, _, _ = _make_controller(compose)

        actual_code = controller.exec_hermes("smoke", ("hermes", "chat", "-q", "Hi"))

        assert actual_code == 7
        assert compose.calls == [
            ("exec_hermes", "apollo-smoke", ("hermes", "chat", "-q", "Hi")),
        ]

        with pytest.raises(domain.InvalidArgumentError):
            controller.exec_hermes("smoke", ())

    def test_should_tear_down_stack_and_return_confirmation(self) -> None:
        compose = FakeComposeRunner()
        controller, _, _, _ = _make_controller(compose)
        expected = domain.TeardownResult(
            task_id="smoke",
            project="apollo-smoke",
            status="down",
        )

        actual = controller.down("smoke")

        assert actual == expected
        assert compose.calls == [("down", "apollo-smoke")]
