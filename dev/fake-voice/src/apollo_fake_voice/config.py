from __future__ import annotations

import dataclasses
import ipaddress
import os
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Mapping

    from apollo_fake_voice.calls import sdp

DEFAULT_HOST = "127.0.0.1"
DEFAULT_PORT = 8000
ANY_PORT = range(1)

_HIGHEST_PORT = 65_535


@dataclasses.dataclass(frozen=True)
class ServerConfig:
    host: str
    port: int
    advertised_addresses: tuple[sdp.Address, ...]
    media_ports: range


def load_config(env: Mapping[str, str] | None = None) -> ServerConfig:
    source = os.environ if env is None else env
    addresses = source.get("FAKE_VOICE_ADVERTISED_ADDRESSES", "").split(",")
    return ServerConfig(
        host=source.get("FAKE_VOICE_HOST", DEFAULT_HOST),
        port=int(source.get("FAKE_VOICE_PORT", str(DEFAULT_PORT))),
        advertised_addresses=tuple(
            ipaddress.ip_address(address.strip())
            for address in addresses
            if address.strip()
        ),
        media_ports=_parse_ports(source.get("FAKE_VOICE_MEDIA_PORTS", "")),
    )


def _parse_ports(raw: str) -> range:
    if not raw.strip():
        return ANY_PORT
    first, _, last = raw.partition("-")
    ports = range(int(first), int(last or first) + 1)
    if not ports or ports[0] < 1 or ports[-1] > _HIGHEST_PORT:
        msg = f"Not a port range such as 40000-40019: {raw!r}"
        raise ValueError(msg)
    return ports
