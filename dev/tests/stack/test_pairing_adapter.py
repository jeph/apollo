from __future__ import annotations

import pytest

from apollo_dev.stack import domain as stack_domain
from apollo_dev.stack import pairing_adapter


class FakeStack(stack_domain.StackController):
    def __init__(self, answer: str) -> None:
        self._answer = answer
        self.commands: list[tuple[str, tuple[str, ...]]] = []

    def info(self, task_id: str) -> stack_domain.StackInfo:
        port = stack_domain.HostPort(stack_domain.LOOPBACK, 32_779)
        return stack_domain.StackInfo(
            stack_domain.build_endpoints(task_id, port, port, port), ()
        )

    def read_hermes(self, task_id: str, command: tuple[str, ...]) -> str:
        self.commands.append((task_id, command))
        return self._answer


class TestStackPairingHost:
    def test_should_issue_a_code_for_the_relay_as_the_device_reaches_it(
        self,
    ) -> None:
        stack = FakeStack('{"pairing_code": "apollo://pair?v=1", "ttl_seconds": 600}')

        code = pairing_adapter.StackPairingHost(stack, "10.0.2.2").issue_code("demo")

        assert code == "apollo://pair?v=1"
        relay = "APOLLO_RELAY_URL=ws://10.0.2.2:32779"
        assert stack.commands == [
            ("demo", ("env", relay, "hermes", "apollo", "pair", "--json"))
        ]

    def test_should_list_the_paired_devices(self) -> None:
        stack = FakeStack('{"devices": [{"device_id": "a"}, {"device_id": "b"}]}')

        host = pairing_adapter.StackPairingHost(stack, "10.0.2.2")

        assert host.paired_device_ids("demo") == {"a", "b"}

    def test_should_not_repeat_the_answer_when_it_is_unexpected(self) -> None:
        stack = FakeStack('{"code": "apollo://pair?psk=synthetic"}')

        with pytest.raises(stack_domain.CommandFailedError) as raised:
            pairing_adapter.StackPairingHost(stack, "10.0.2.2").issue_code("demo")

        assert str(raised.value) == (
            "Hermes answered something unexpected: pairing_code"
        )
