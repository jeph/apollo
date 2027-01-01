from __future__ import annotations

import subprocess
import sys
import time
import uuid
from typing import TYPE_CHECKING

from apollo_dev.mac import bridge, domain

if TYPE_CHECKING:
    from apollo_dev.mac import vm_files

HOST_SEEN_FROM_VM = "192.168.64.1"
_START_SECONDS = 30.0
_POLL_SECONDS = 0.1


class ProcessBridges:
    def __init__(self, files: vm_files.VmFiles, host: str = HOST_SEEN_FROM_VM) -> None:
        self._files = files
        self._host = host

    def connect(self, vm: str, address: str, ports: domain.StackPorts) -> None:
        plan_file = self._files.bridge_plan(vm)
        wanted = bridge.Plan(
            id=uuid.uuid4().hex,
            host=self._host,
            guest=address,
            tcp_ports=ports.tcp,
            udp_ports=ports.udp,
        )
        log = self._files.bridge_log(vm)
        deadline = time.monotonic() + _START_SECONDS
        # An earlier bridge lets go of its ports a moment after its plan changes.
        plan_file.write_text(wanted.model_dump_json())
        while not self._starts(vm, deadline):
            if time.monotonic() >= deadline:
                plan_file.unlink(missing_ok=True)
                msg = (
                    "The VM can't be connected to the stack. Only one VM at a time can "
                    f"use a stack. {log.read_text().strip()}"
                )
                raise domain.MacError(msg)
            time.sleep(_POLL_SECONDS)

    def _starts(self, vm: str, deadline: float) -> bool:
        log = self._files.bridge_log(vm)
        argv = [
            sys.executable,
            "-m",
            bridge.__name__,
            str(self._files.bridge_plan(vm)),
        ]
        with log.open("wb") as output:
            process = subprocess.Popen(  # noqa: S603 -- argv is built above, without a shell
                argv,
                stdin=subprocess.DEVNULL,
                stdout=output,
                stderr=output,
                start_new_session=True,
            )
        while bridge.READY not in log.read_text().splitlines():
            if process.poll() is not None or time.monotonic() >= deadline:
                return False
            time.sleep(_POLL_SECONDS)
        return True
