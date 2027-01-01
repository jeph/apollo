from __future__ import annotations

import contextlib
import socket
import socketserver
import threading
import time
from typing import TYPE_CHECKING

import pytest

from apollo_dev.mac import bridge_adapter, domain, vm_files

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Generator, Iterator

_VM_SIDE = "::1"
_VM = "apollo-demo"


class _EchoStream(socketserver.StreamRequestHandler):
    def handle(self) -> None:
        self.wfile.write(b"echo " + self.rfile.read())


class _EchoDatagram(socketserver.DatagramRequestHandler):
    def handle(self) -> None:
        self.wfile.write(b"echo " + self.rfile.read())


@contextlib.contextmanager
def _serving(server: socketserver.TCPServer) -> Generator[int]:
    thread = threading.Thread(target=server.serve_forever)
    thread.start()
    try:
        yield int(server.socket.getsockname()[1])
    finally:
        server.shutdown()
        thread.join()
        server.server_close()


@pytest.fixture
def stack_ports() -> Iterator[domain.StackPorts]:
    with (
        _serving(socketserver.ThreadingTCPServer(("127.0.0.1", 0), _EchoStream)) as tcp,
        _serving(socketserver.UDPServer(("127.0.0.1", 0), _EchoDatagram)) as udp,
    ):
        yield domain.StackPorts((tcp,), (udp,))


@pytest.fixture
def files(tmp_path: pathlib.Path) -> Iterator[vm_files.VmFiles]:
    created = vm_files.VmFiles(tmp_path)
    yield created
    created.remove(_VM)


def _ask_tcp(port: int, question: bytes) -> bytes:
    with socket.create_connection((_VM_SIDE, port), timeout=10) as connection:
        connection.sendall(question)
        connection.shutdown(socket.SHUT_WR)
        with connection.makefile("rb") as answer:
            return answer.read()


def _is_reachable(port: int) -> bool:
    try:
        socket.create_connection((_VM_SIDE, port), timeout=10).close()
    except ConnectionRefusedError:
        return False
    return True


def _udp_client(port: int) -> socket.socket:
    client = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM)
    client.settimeout(10)
    client.connect((_VM_SIDE, port))
    return client


class TestProcessBridges:
    def test_should_pass_a_long_answer_through_unchanged(
        self, files: vm_files.VmFiles, stack_ports: domain.StackPorts
    ) -> None:
        question = bytes(range(256)) * 4096

        bridge_adapter.ProcessBridges(files, _VM_SIDE).connect(
            _VM, _VM_SIDE, stack_ports
        )

        assert _ask_tcp(stack_ports.tcp[0], question) == b"echo " + question

    def test_should_answer_each_udp_client_by_itself(
        self, files: vm_files.VmFiles, stack_ports: domain.StackPorts
    ) -> None:
        bridge_adapter.ProcessBridges(files, _VM_SIDE).connect(
            _VM, _VM_SIDE, stack_ports
        )

        port = stack_ports.udp[0]
        with _udp_client(port) as one, _udp_client(port) as two:
            one.send(b"one")
            two.send(b"two")

            assert (one.recv(99), two.recv(99)) == (b"echo one", b"echo two")

    def test_should_take_over_from_an_earlier_bridge(
        self, files: vm_files.VmFiles, stack_ports: domain.StackPorts
    ) -> None:
        bridges = bridge_adapter.ProcessBridges(files, _VM_SIDE)
        bridges.connect(_VM, _VM_SIDE, stack_ports)
        bridges.connect(_VM, _VM_SIDE, stack_ports)

        assert _ask_tcp(stack_ports.tcp[0], b"again") == b"echo again"

    def test_should_end_when_the_files_of_the_vm_are_removed(
        self, files: vm_files.VmFiles, stack_ports: domain.StackPorts
    ) -> None:
        bridge_adapter.ProcessBridges(files, _VM_SIDE).connect(
            _VM, _VM_SIDE, stack_ports
        )

        files.remove(_VM)

        deadline = time.monotonic() + 10
        while _is_reachable(stack_ports.tcp[0]) and time.monotonic() < deadline:
            time.sleep(0.05)
        assert not _is_reachable(stack_ports.tcp[0])

    def test_should_end_with_the_stack(self, files: vm_files.VmFiles) -> None:
        with _serving(
            socketserver.ThreadingTCPServer(("127.0.0.1", 0), _EchoStream)
        ) as port:
            ports = domain.StackPorts((port,), ())
            bridge_adapter.ProcessBridges(files, _VM_SIDE).connect(_VM, _VM_SIDE, ports)
            was_reachable = _is_reachable(port)

        deadline = time.monotonic() + 10
        while _is_reachable(port) and time.monotonic() < deadline:
            time.sleep(0.05)
        assert (was_reachable, _is_reachable(port)) == (True, False)

    def test_should_serve_nobody_but_the_vm(
        self, files: vm_files.VmFiles, stack_ports: domain.StackPorts
    ) -> None:
        bridge_adapter.ProcessBridges(files, _VM_SIDE).connect(
            _VM, "fd00::7", stack_ports
        )

        with _udp_client(stack_ports.udp[0]) as client:
            client.settimeout(0.5)
            client.send(b"let me in")
            with pytest.raises(TimeoutError):
                client.recv(99)
        with socket.create_connection((_VM_SIDE, stack_ports.tcp[0])) as connection:
            assert connection.recv(99) == b""
