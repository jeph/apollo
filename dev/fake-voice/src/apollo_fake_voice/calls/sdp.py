from __future__ import annotations

import ipaddress
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Iterable, Sequence

type Address = ipaddress.IPv4Address | ipaddress.IPv6Address

_CANDIDATE = "a=candidate:"
_CANDIDATE_ADDRESS = 4
_CONNECTION = "c="
_MEDIA = "m="
_ONLY_RECEIVES = "a=recvonly"
_SENDER = ("a=ssrc", "a=msid:")


def without_candidates(offer: str) -> str:
    return _join(
        line
        for line in offer.splitlines()
        if line != "a=end-of-candidates" and not line.startswith(_CANDIDATE)
    )


def without_idle_senders(answer: str) -> str:
    """Drop the senders that aiortc names for media it only receives.

    Android's WebRTC gets ready for their pictures and crashes without a decoder.
    """
    sections: list[list[str]] = [[]]
    for line in answer.splitlines():
        if line.startswith(_MEDIA):
            sections.append([])
        sections[-1].append(line)
    return _join(line for section in sections for line in _without_sender(section))


def _without_sender(section: Sequence[str]) -> Sequence[str]:
    if _ONLY_RECEIVES not in section:
        return section
    return [line for line in section if not line.startswith(_SENDER)]


def advertise(answer: str, addresses: Sequence[Address]) -> str:
    if not addresses:
        return answer
    lines: list[str] = []
    for line in answer.splitlines():
        lines.extend(_advertised_lines(line, addresses))
    return _join(lines)


def _advertised_lines(line: str, addresses: Sequence[Address]) -> list[str]:
    if line.startswith(_CONNECTION):
        first = addresses[0]
        return [f"c=IN IP{first.version} {first}"]
    if not line.startswith(_CANDIDATE):
        return [line]
    fields = line.split(" ")
    version = ipaddress.ip_address(fields[_CANDIDATE_ADDRESS]).version
    before, after = fields[:_CANDIDATE_ADDRESS], fields[_CANDIDATE_ADDRESS + 1 :]
    return [
        " ".join([*before, str(address), *after])
        for address in addresses
        if address.version == version
    ]


def has_candidates(answer: str) -> bool:
    return any(line.startswith(_CANDIDATE) for line in answer.splitlines())


def _join(lines: Iterable[str]) -> str:
    return "".join(f"{line}\r\n" for line in lines)
