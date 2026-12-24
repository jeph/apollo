from __future__ import annotations

import json
import pathlib

import pytest
from cryptography import exceptions
from cryptography.hazmat.primitives.ciphers import aead

from apollo_plugin.push import domain, preview
from apollo_plugin.shared import base64url

_SCHEMA_PATH = pathlib.Path(__file__).resolve().parents[3] / "schema"
_VECTOR_PATH = _SCHEMA_PATH / "push_preview.json"
_APPROVAL_VECTOR_PATH = _SCHEMA_PATH / "push_approval_preview.json"
_KEY = bytes(range(32))
_AAD = b"apollo.push.v1:thread-1:inbox"


def _encrypt(title: str, body: str) -> bytes:
    encoded = preview.PreviewCipher(random_bytes=bytes).encrypt(
        key=_KEY,
        conversation_id="thread-1",
        kind=domain.Kind.INBOX,
        content=domain.Preview(title, body),
    )
    return base64url.decode(encoded)


def _decrypt(payload: bytes, aad: bytes = _AAD) -> object:
    plaintext = aead.ChaCha20Poly1305(_KEY).decrypt(payload[:12], payload[12:], aad)
    return json.loads(plaintext)


class TestApprovalPreview:
    def test_should_match_the_shared_approval_vector(self) -> None:
        vector = json.loads(_APPROVAL_VECTOR_PATH.read_text(encoding="utf-8"))
        nonce = bytes.fromhex(vector["nonce_hex"])

        encoded = preview.PreviewCipher(random_bytes=lambda _: nonce).encrypt(
            key=bytes.fromhex(vector["key_hex"]),
            conversation_id=vector["conversation_id"],
            kind=domain.Kind(vector["kind"]),
            content=domain.Preview(
                vector["title"], vector["body"], domain.Approval(**vector["approval"])
            ),
        )

        assert encoded == vector["preview"]

    @pytest.mark.parametrize(
        ("body", "shown", "actionable"),
        [
            ("ls", "ls", True),
            ("one\ntwo\nthree\n", "one\ntwo\nthree", True),
            ("one\ntwo\nthree\nrm -rf ~", "one\ntwo\nthree\n…", False),
            ("é" * 240, "é" * 240, True),
            ("é" * 241, "é" * 241, False),
        ],
    )
    def test_should_offer_approval_only_when_the_whole_command_is_shown(
        self, body: str, shown: str, *, actionable: bool
    ) -> None:
        encoded = preview.PreviewCipher(random_bytes=bytes).encrypt(
            key=_KEY,
            conversation_id="thread-1",
            kind=domain.Kind.INBOX,
            content=domain.Preview(
                "Approval needed",
                body,
                domain.Approval("approval:1", "Allow Once", "Deny"),
            ),
        )

        expected: dict[str, object] = {"title": "Approval needed", "body": shown}
        if actionable:
            expected["approval"] = {
                "prompt_id": "approval:1",
                "approve_label": "Allow Once",
                "deny_label": "Deny",
            }
        assert _decrypt(base64url.decode(encoded)) == expected

    def test_should_drop_the_buttons_rather_than_exceed_the_push_limit(self) -> None:
        encoded = preview.PreviewCipher(random_bytes=bytes).encrypt(
            key=_KEY,
            conversation_id="thread-1",
            kind=domain.Kind.INBOX,
            content=domain.Preview(
                "\x00" * 160,
                "\x01" * 200,
                domain.Approval("approval:1", "Allow Once", "Deny"),
            ),
        )

        payload = base64url.decode(encoded)
        assert len(payload) <= 2250
        assert _decrypt(payload) == {"title": "\x00" * 160, "body": "\x01" * 200}


class TestPreviewCipher:
    def test_should_match_the_shared_preview_vector(self) -> None:
        vector = json.loads(_VECTOR_PATH.read_text(encoding="utf-8"))
        nonce = bytes.fromhex(vector["nonce_hex"])
        cipher = preview.PreviewCipher(random_bytes=lambda size: nonce[:size])

        encoded = cipher.encrypt(
            key=bytes.fromhex(vector["key_hex"]),
            conversation_id=vector["conversation_id"],
            kind=domain.Kind(vector["kind"]),
            content=domain.Preview(vector["title"], vector["body"]),
        )

        assert encoded == vector["preview"]

    def test_should_use_a_fresh_nonce_for_each_preview(self) -> None:
        nonces = iter((b"a" * 12, b"b" * 12))
        cipher = preview.PreviewCipher(random_bytes=lambda size: next(nonces)[:size])

        def encrypt() -> str:
            return cipher.encrypt(
                key=_KEY,
                conversation_id="thread-1",
                kind=domain.Kind.INBOX,
                content=domain.Preview("Notes", "Unchanged"),
            )

        first = encrypt()
        second = encrypt()

        assert first != second
        assert _decrypt(base64url.decode(second)) == {
            "title": "Notes",
            "body": "Unchanged",
        }

    def test_should_authenticate_the_ciphertext(self) -> None:
        payload = bytearray(_encrypt("Notes", "Review"))
        payload[12] ^= 1

        with pytest.raises(exceptions.InvalidTag):
            _decrypt(bytes(payload))

    @pytest.mark.parametrize(
        "aad",
        [b"apollo.push.v1:thread-2:inbox", b"apollo.push.v1:thread-1:reply"],
    )
    def test_should_authenticate_the_conversation_and_kind(self, aad: bytes) -> None:
        payload = _encrypt("Notes", "Review")

        with pytest.raises(exceptions.InvalidTag):
            _decrypt(payload, aad)

    def test_should_preview_the_title_and_first_lines_only(self) -> None:
        payload = _encrypt("Notes\nDetails", "\nOne\nTwo\nThree\nFour")

        assert _decrypt(payload) == {"title": "Notes", "body": "One\nTwo\nThree"}

    @pytest.mark.parametrize(
        ("fragment", "repetitions"),
        [("x", 2197), ('a"\\\x00é', 169), ("\U00020bb7", 549)],
    )
    def test_should_fit_complete_utf8_characters_including_json_escapes(
        self,
        fragment: str,
        repetitions: int,
    ) -> None:
        payload = _encrypt("Now", fragment * 10_000)

        assert len(payload) <= 2250
        assert _decrypt(payload) == {"title": "Now", "body": fragment * repetitions}

    def test_should_leave_room_for_the_body_with_an_oversized_title(self) -> None:
        title = "\x00" * 10_000

        payload = _encrypt(title, "First line")

        assert len(payload) <= 2250
        assert _decrypt(payload) == {"title": title[:160], "body": "First line"}
