from __future__ import annotations

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import x25519

from apollo_plugin.credentials import domain


class X25519KeyPairGenerator:
    def generate(self) -> domain.KeyPair:
        private = x25519.X25519PrivateKey.generate()
        private_bytes = private.private_bytes(
            encoding=serialization.Encoding.Raw,
            format=serialization.PrivateFormat.Raw,
            encryption_algorithm=serialization.NoEncryption(),
        )
        public_bytes = private.public_key().public_bytes(
            encoding=serialization.Encoding.Raw,
            format=serialization.PublicFormat.Raw,
        )
        return domain.KeyPair(private_key=private_bytes, public_key=public_bytes)

    def derive_public_key(self, private_key: bytes) -> bytes:
        if len(private_key) != domain.KEY_BYTE_LENGTH:
            raise domain.InvalidKeyLengthError(
                domain.KeyField.PRIVATE_KEY,
                len(private_key),
            )
        private = x25519.X25519PrivateKey.from_private_bytes(private_key)
        return private.public_key().public_bytes(
            encoding=serialization.Encoding.Raw,
            format=serialization.PublicFormat.Raw,
        )
