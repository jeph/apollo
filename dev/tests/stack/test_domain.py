from __future__ import annotations

import pytest

from apollo_dev.stack import domain
from tests.stack import fakes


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
        compose = fakes.FakeComposeRunner(ports=fakes.default_ports("apollo-smoke"))
        controller, _, _, _ = fakes.make_controller(compose)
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
            ("resolve_port", "apollo-smoke", "relay", 8080),
            ("resolve_port", "apollo-smoke", "fake-llm", 8000),
            ("resolve_port", "apollo-smoke", "fake-voice", 8000),
        ]

    def test_should_keep_the_media_ports_of_a_running_stack(self) -> None:
        running = range(40_500, 40_510)
        compose = fakes.FakeComposeRunner(
            ports=fakes.default_ports("apollo-smoke"), media_ports=running
        )
        controller, _, _, _ = fakes.make_controller(compose)

        controller.up("smoke")

        assert ("up", "apollo-smoke", running) in compose.calls

    def test_should_return_endpoints_and_service_statuses_for_info(self) -> None:
        compose = fakes.FakeComposeRunner(ports=fakes.default_ports("apollo-smoke"))
        controller, _, _, _ = fakes.make_controller(compose)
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
            services=fakes.SERVICES,
        )

        actual = controller.info("smoke")

        assert actual == expected

    def test_should_check_the_health_of_every_service(self) -> None:
        compose = fakes.FakeComposeRunner(ports=fakes.default_ports("apollo-smoke"))
        controller, relay_checker, llm_checker, voice_checker = fakes.make_controller(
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

    def test_should_only_look_up_the_service_that_is_asked_for(self) -> None:
        compose = fakes.FakeComposeRunner(ports=fakes.default_ports("apollo-smoke"))
        controller, _, _, _ = fakes.make_controller(compose)

        url = controller.resolve_url("smoke", "fake-llm")

        assert url == "http://127.0.0.1:32778"
        assert compose.calls == [("resolve_port", "apollo-smoke", "fake-llm", 8000)]

    def test_should_forward_logs(self) -> None:
        compose = fakes.FakeComposeRunner(logs_exit_code=0)
        controller, _, _, _ = fakes.make_controller(compose)

        assert controller.logs("smoke", service="hermes", tail=50) == 0
        assert compose.calls == [("logs", "apollo-smoke", "hermes", 50)]

    def test_should_forward_exec_hermes_and_reject_empty_command(self) -> None:
        compose = fakes.FakeComposeRunner(exec_exit_code=7)
        controller, _, _, _ = fakes.make_controller(compose)

        actual_code = controller.exec_hermes("smoke", ("hermes", "chat", "-q", "Hi"))

        assert actual_code == 7
        assert compose.calls == [
            ("exec_hermes", "apollo-smoke", ("hermes", "chat", "-q", "Hi")),
        ]

        with pytest.raises(domain.InvalidArgumentError):
            controller.exec_hermes("smoke", ())

    def test_should_tear_down_stack_and_return_confirmation(self) -> None:
        compose = fakes.FakeComposeRunner()
        controller, _, _, _ = fakes.make_controller(compose)
        expected = domain.TeardownResult(
            task_id="smoke",
            project="apollo-smoke",
            status="down",
        )

        actual = controller.down("smoke")

        assert actual == expected
        assert compose.calls == [("down", "apollo-smoke")]
