from __future__ import annotations

import dataclasses
import json
from typing import TYPE_CHECKING

from cryptography.hazmat.primitives.ciphers import aead

from apollo_plugin.shared import base64url

if TYPE_CHECKING:
    from collections.abc import Callable

    from apollo_plugin.push import domain

_NONCE_BYTES = 12
_TAG_BYTES = 16
_MAX_PLAINTEXT_BYTES = 2250 - _NONCE_BYTES - _TAG_BYTES
_MAX_TITLE_CHARS = 160
_MAX_BODY_LINES = 3
_MAX_APPROVAL_CHARS = 240


class PreviewCipher:
    def __init__(self, random_bytes: Callable[[int], bytes]) -> None:
        self._random_bytes = random_bytes

    def encrypt(
        self,
        *,
        key: bytes,
        conversation_id: str,
        kind: domain.Kind,
        content: domain.Preview,
    ) -> str:
        nonce = self._random_bytes(_NONCE_BYTES)
        aad = f"apollo.push.v1:{conversation_id}:{kind.value}".encode()
        ciphertext = aead.ChaCha20Poly1305(key).encrypt(nonce, _plaintext(content), aad)
        return base64url.encode_nopad(nonce + ciphertext)


def _plaintext(content: domain.Preview) -> bytes:
    approval = content.approval
    heading = content.title[:_MAX_TITLE_CHARS].strip().partition("\n")[0].rstrip()
    lines = content.body[:_MAX_PLAINTEXT_BYTES].strip().split("\n", _MAX_BODY_LINES)
    text = "\n".join(lines[:_MAX_BODY_LINES])

    def encode(end: int, **extra: object) -> bytes:
        return json.dumps(
            {"title": heading, "body": text[:end], **extra},
            ensure_ascii=False,
            separators=(",", ":"),
        ).encode()

    whole = text == content.body.strip()
    if approval is not None and not whole:
        text += "\n…"

    # Never offer to approve a command the notification cannot show in full.
    if approval is not None and whole and len(text) <= _MAX_APPROVAL_CHARS:
        actionable = encode(len(text), approval=dataclasses.asdict(approval))
        if len(actionable) <= _MAX_PLAINTEXT_BYTES:
            return actionable

    full = encode(len(text))
    if len(full) <= _MAX_PLAINTEXT_BYTES:
        return full

    lower, upper = 0, len(text)
    while lower + 1 < upper:
        middle = (lower + upper) // 2
        if len(encode(middle)) <= _MAX_PLAINTEXT_BYTES:
            lower = middle
        else:
            upper = middle
    return encode(lower)
