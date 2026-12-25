from __future__ import annotations

from concurrent import futures
from typing import TYPE_CHECKING

import grpc
import pytest
from google.protobuf import empty_pb2, wrappers_pb2

from apollo_dev.device import android_sdk, domain, grpc_clipboard_adapter

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Iterator

_PID = 4242


class EmulatorService:
    def __init__(self) -> None:
        self.clipboard = ""
        self._server = grpc.server(futures.ThreadPoolExecutor(max_workers=1))
        handler = grpc.unary_unary_rpc_method_handler(
            self._set_clipboard,
            request_deserializer=wrappers_pb2.StringValue.FromString,
            response_serializer=empty_pb2.Empty.SerializeToString,
        )
        self._server.add_generic_rpc_handlers(
            (
                grpc.method_handlers_generic_handler(
                    "android.emulation.control.EmulatorController",
                    {"setClipboard": handler},
                ),
            )
        )
        self.port = self._server.add_insecure_port("127.0.0.1:0")
        self._server.start()

    def stop(self) -> None:
        self._server.stop(None).wait()

    def _set_clipboard(
        self, clip: wrappers_pb2.StringValue, context: grpc.ServicerContext
    ) -> empty_pb2.Empty:
        if ("authorization", "Bearer synthetic") not in context.invocation_metadata():
            context.abort(grpc.StatusCode.UNAUTHENTICATED, "wrong token")
        self.clipboard = clip.value
        return empty_pb2.Empty()


@pytest.fixture
def service() -> Iterator[EmulatorService]:
    running = EmulatorService()
    yield running
    running.stop()


@pytest.fixture
def sdk(tmp_path: pathlib.Path) -> android_sdk.AndroidSdk:
    return android_sdk.AndroidSdk(tmp_path, tmp_path, tmp_path, None)


def _write(sdk: android_sdk.AndroidSdk, service: EmulatorService, text: str) -> None:
    emulator = domain.Emulator("apollo-demo", _PID, 5554, service.port)
    grpc_clipboard_adapter.EmulatorClipboard(sdk).write(emulator, text)


class TestEmulatorClipboard:
    def test_should_sign_in_with_the_token_the_emulator_published(
        self, service: EmulatorService, sdk: android_sdk.AndroidSdk
    ) -> None:
        sdk.running_file(_PID).write_text("grpc.port=1\ngrpc.token=synthetic\n")

        _write(sdk, service, "apollo://pair?v=2&name=Größe 📱")

        assert service.clipboard == "apollo://pair?v=2&name=Größe 📱"

    def test_should_fail_when_the_emulator_refuses_the_token(
        self, service: EmulatorService, sdk: android_sdk.AndroidSdk
    ) -> None:
        sdk.running_file(_PID).write_text("grpc.token=outdated\n")

        with pytest.raises(domain.DeviceError, match="wrong token"):
            _write(sdk, service, "text")

    def test_should_fail_when_the_emulator_published_no_token(
        self, service: EmulatorService, sdk: android_sdk.AndroidSdk
    ) -> None:
        with pytest.raises(domain.DeviceError, match="did not publish the token"):
            _write(sdk, service, "text")
