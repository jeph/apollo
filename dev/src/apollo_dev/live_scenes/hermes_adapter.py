from __future__ import annotations

from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from apollo_dev.stack import domain as stack_domain

_FINISH_WAITING_COMMANDS = "pkill -x sleep; true"


class StackHermes:
    def __init__(self, stack: stack_domain.StackController, task_id: str) -> None:
        self._stack = stack
        self._task_id = task_id

    def finish_work(self) -> None:
        self._stack.read_hermes(self._task_id, ("sh", "-c", _FINISH_WAITING_COMMANDS))
