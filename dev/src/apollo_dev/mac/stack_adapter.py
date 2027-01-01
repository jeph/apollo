from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.mac import domain
from apollo_dev.stack import pairing_adapter

if TYPE_CHECKING:
    from apollo_dev.stack import domain as stack_domain


class VmStack(pairing_adapter.StackPairingHost):
    def __init__(self, stack: stack_domain.StackController, host: str) -> None:
        super().__init__(stack, host)
        self._controller = stack

    def ports(self, task_id: str) -> domain.StackPorts:
        endpoints = self._controller.info(task_id).endpoints
        return domain.StackPorts(
            tcp=(
                endpoints.relay_port,
                endpoints.fake_llm_port,
                endpoints.fake_voice_port,
            ),
            udp=tuple(self._controller.media_ports(task_id)),
        )
