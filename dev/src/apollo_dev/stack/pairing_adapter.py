from __future__ import annotations

import pydantic

from apollo_dev.stack import domain


class _PairingSessionDto(pydantic.BaseModel):
    pairing_code: str


class _PairedDeviceDto(pydantic.BaseModel):
    device_id: str


class _PairedDevicesDto(pydantic.BaseModel):
    devices: tuple[_PairedDeviceDto, ...]


class StackPairingHost:
    def __init__(self, stack: domain.StackController, host: str) -> None:
        self._stack = stack
        self._host = host

    def issue_code(self, task_id: str) -> str:
        port = self._stack.info(task_id).endpoints.relay_port
        relay_url = f"ws://{self._host}:{port}"
        output = self._stack.read_hermes(
            task_id,
            (
                "env",
                f"APOLLO_RELAY_URL={relay_url}",
                "hermes",
                "apollo",
                "pair",
                "--json",
            ),
        )
        return _decode(_PairingSessionDto, output).pairing_code

    def paired_device_ids(self, task_id: str) -> frozenset[str]:
        output = self._stack.read_hermes(
            task_id, ("hermes", "apollo", "devices", "--json")
        )
        listed = _decode(_PairedDevicesDto, output)
        return frozenset(device.device_id for device in listed.devices)


def _decode[Dto: pydantic.BaseModel](dto: type[Dto], output: str) -> Dto:
    try:
        return dto.model_validate_json(output)
    except pydantic.ValidationError as error:
        fields = ", ".join(
            ".".join(map(str, item["loc"])) or item["type"] for item in error.errors()
        )
        msg = f"Hermes answered something unexpected: {fields}"
        raise domain.CommandFailedError(msg) from error
