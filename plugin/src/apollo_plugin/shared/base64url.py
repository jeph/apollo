from __future__ import annotations

import base64
import binascii


def encode_nopad(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def encode_padded(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).decode("ascii")


def decode(raw: str) -> bytes:
    if not raw or not raw.isascii():
        msg = "base64url input must be non-empty ASCII"
        raise ValueError(msg)
    padding = "=" * (-len(raw) % 4)
    try:
        return base64.urlsafe_b64decode(raw + padding)
    except (binascii.Error, ValueError) as exc:
        msg = f"invalid base64url input: {exc}"
        raise ValueError(msg) from exc
