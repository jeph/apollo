from __future__ import annotations

import pytest

from apollo_dev.stack import domain


class FakeComposeRunner:
    def __init__(
        self,
        ports: dict[tuple[str, str, int], domain.HostPort] | None = None,
        services: tuple[domain.ServiceStatus, ...] = (),
        logs_exit_code: int = 0,
        exec_exit_code: int = 0,
    ) -> None:
        self._ports = {} if ports is None else ports
        self._services = services
        self._logs_exit_code = logs_exit_code
        self._exec_exit_code = exec_exit_code
        self.calls: list[tuple[object, ...]] = []

    def up(self, project: str) -> None:
        self.calls.append(("up", project))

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


def _default_ports(project: str) -> dict[tuple[str, str, int], domain.HostPort]:
    return {
        (project, "relay", 8080): domain.HostPort(host="127.0.0.1", port=32779),
        (project, "fake-llm", 8000): domain.HostPort(host="127.0.0.1", port=32778),
    }


def _make_controller(
    compose: FakeComposeRunner,
) -> tuple[domain.StackController, FakeRelayHealthChecker, FakeLlmHealthChecker]:
    relay_checker = FakeRelayHealthChecker(
        domain.RelayHealth(status="ok", service="apollo-relay"),
    )
    llm_checker = FakeLlmHealthChecker(
        domain.LlmHealthSummary(status="ok", model="fake-gpt"),
    )
    controller = domain.StackController(
        compose=compose,
        relay_health=relay_checker,
        llm_health=llm_checker,
    )
    return controller, relay_checker, llm_checker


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
        controller, _, _ = _make_controller(compose)
        expected = domain.StackEndpoints(
            task_id="smoke",
            project="apollo-smoke",
            relay_port=32779,
            fake_llm_port=32778,
            relay_http_url="http://127.0.0.1:32779",
            relay_ws_url="ws://127.0.0.1:32779",
            fake_llm_url="http://127.0.0.1:32778",
            android_adb_reverse="adb reverse tcp:32779 tcp:32779",
        )

        actual = controller.up("smoke")

        assert actual == expected
        assert compose.calls == [
            ("up", "apollo-smoke"),
            ("resolve_port", "apollo-smoke", "relay", 8080),
            ("resolve_port", "apollo-smoke", "fake-llm", 8000),
        ]

    def test_should_return_endpoints_and_service_statuses_for_info(self) -> None:
        services = (
            domain.ServiceStatus(
                service="relay",
                name="apollo-smoke-relay-1",
                state="running",
                health="healthy",
            ),
            domain.ServiceStatus(
                service="hermes",
                name="apollo-smoke-hermes-1",
                state="running",
                health="healthy",
            ),
        )
        compose = FakeComposeRunner(
            ports=_default_ports("apollo-smoke"),
            services=services,
        )
        controller, _, _ = _make_controller(compose)
        expected = domain.StackInfo(
            endpoints=domain.StackEndpoints(
                task_id="smoke",
                project="apollo-smoke",
                relay_port=32779,
                fake_llm_port=32778,
                relay_http_url="http://127.0.0.1:32779",
                relay_ws_url="ws://127.0.0.1:32779",
                fake_llm_url="http://127.0.0.1:32778",
                android_adb_reverse="adb reverse tcp:32779 tcp:32779",
            ),
            services=services,
        )

        actual = controller.info("smoke")

        assert actual == expected

    def test_should_check_both_relay_and_llm_health_endpoints(self) -> None:
        compose = FakeComposeRunner(ports=_default_ports("apollo-smoke"))
        controller, relay_checker, llm_checker = _make_controller(compose)
        expected = domain.StackHealth(
            task_id="smoke",
            project="apollo-smoke",
            relay=domain.RelayHealth(status="ok", service="apollo-relay"),
            llm=domain.LlmHealthSummary(status="ok", model="fake-gpt"),
        )

        actual = controller.health("smoke")

        assert actual == expected
        assert relay_checker.checked_urls == ["http://127.0.0.1:32779"]
        assert llm_checker.checked_urls == ["http://127.0.0.1:32778"]

    def test_should_forward_logs_and_reject_non_positive_tail(self) -> None:
        compose = FakeComposeRunner(logs_exit_code=0)
        controller, _, _ = _make_controller(compose)

        assert controller.logs("smoke", service="hermes", tail=50) == 0
        assert compose.calls == [("logs", "apollo-smoke", "hermes", 50)]

        with pytest.raises(domain.InvalidArgumentError):
            controller.logs("smoke", tail=0)

    def test_should_forward_exec_hermes_and_reject_empty_command(self) -> None:
        compose = FakeComposeRunner(exec_exit_code=7)
        controller, _, _ = _make_controller(compose)

        actual_code = controller.exec_hermes("smoke", ("hermes", "chat", "-q", "Hi"))

        assert actual_code == 7
        assert compose.calls == [
            ("exec_hermes", "apollo-smoke", ("hermes", "chat", "-q", "Hi")),
        ]

        with pytest.raises(domain.InvalidArgumentError):
            controller.exec_hermes("smoke", ())

    def test_should_tear_down_stack_and_return_confirmation(self) -> None:
        compose = FakeComposeRunner()
        controller, _, _ = _make_controller(compose)
        expected = domain.TeardownResult(
            task_id="smoke",
            project="apollo-smoke",
            status="down",
        )

        actual = controller.down("smoke")

        assert actual == expected
        assert compose.calls == [("down", "apollo-smoke")]
