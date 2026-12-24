from __future__ import annotations

import socket
import zlib

from apollo_dev.stack import domain

_FIRST_PORT = 40_000
_PORTS_PER_STACK = 10
_STACKS = 900


def is_free(port: int) -> bool:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        try:
            probe.bind((domain.LOOPBACK, port))
        except OSError:
            return False
    return True


class FreeMediaPorts:
    def pick(self, project: str) -> range:
        preferred = zlib.crc32(project.encode()) % _STACKS
        for offset in range(_STACKS):
            place = (preferred + offset) % _STACKS
            first = _FIRST_PORT + place * _PORTS_PER_STACK
            ports = range(first, first + _PORTS_PER_STACK)
            if all(is_free(port) for port in ports):
                return ports
        msg = "No free UDP ports for the fake voice."
        raise domain.CommandFailedError(msg)
