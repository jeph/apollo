from __future__ import annotations

from typing import TYPE_CHECKING

import grpc
from google.protobuf import empty_pb2, wrappers_pb2

from apollo_dev.device import domain
from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    from apollo_dev.device import android_sdk

_SET_CLIPBOARD = "/android.emulation.control.EmulatorController/setClipboard"
_PUBLISHED_PREFIX = "grpc.token="
_TIMEOUT_SECONDS = 60.0


class EmulatorClipboard:
    def __init__(self, sdk: android_sdk.AndroidSdk) -> None:
        self._sdk = sdk

    def write(self, emulator: domain.Emulator, text: str) -> None:
        # The emulator's ClipData message is encoded exactly like StringValue.
        clip = wrappers_pb2.StringValue(value=text)
        address = f"{stack_domain.LOOPBACK}:{emulator.grpc_port}"
        metadata = (("authorization", f"Bearer {self._token(emulator)}"),)
        with grpc.insecure_channel(address) as channel:
            set_clipboard = channel.unary_unary(
                _SET_CLIPBOARD,
                request_serializer=wrappers_pb2.StringValue.SerializeToString,
                response_deserializer=empty_pb2.Empty.FromString,
            )
            try:
                set_clipboard(clip, timeout=_TIMEOUT_SECONDS, metadata=metadata)
            except grpc.RpcError as error:
                msg = f"Could not set the clipboard of {emulator.serial}: {error}"
                raise domain.DeviceError(msg) from error

    def _token(self, emulator: domain.Emulator) -> str:
        try:
            details = self._sdk.running_file(emulator.pid).read_text()
        except FileNotFoundError:
            details = ""
        for line in details.splitlines():
            if line.startswith(_PUBLISHED_PREFIX):
                return line.removeprefix(_PUBLISHED_PREFIX)
        msg = f"{emulator.serial} did not publish the token for its clipboard."
        raise domain.DeviceError(msg)
