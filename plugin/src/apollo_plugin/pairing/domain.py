from __future__ import annotations

import dataclasses
import datetime as dt
from typing import TYPE_CHECKING, Protocol
from urllib import parse as urllib_parse

from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.shared import base64url

if TYPE_CHECKING:
    from collections.abc import Callable

PAIRING_URI_SCHEME = "apollo"
PAIRING_URI_HOST = "pair"
PAIRING_CODE_VERSION = 2

DEFAULT_PAIRING_TTL_SECONDS = 300
MIN_PAIRING_TTL_SECONDS = 30
MAX_PAIRING_TTL_SECONDS = 900

CHALLENGE_ID_BYTE_LENGTH = 16
DEVICE_ID_BYTE_LENGTH = 16

_PARAM_VERSION = "v"
_PARAM_RELAY = "relay"
_PARAM_MAILBOX = "mailbox"
_PARAM_PUBLIC_KEY = "pk"
_PARAM_PSK = "psk"
_PARAM_CHALLENGE = "challenge"
_PARAM_RELAY_ACCESS = "relay_password"
_REQUIRED_PARAMS = frozenset(
    {
        _PARAM_VERSION,
        _PARAM_RELAY,
        _PARAM_MAILBOX,
        _PARAM_PUBLIC_KEY,
        _PARAM_PSK,
        _PARAM_CHALLENGE,
    }
)
_OPTIONAL_PARAMS = frozenset({_PARAM_RELAY_ACCESS})
_MAX_DEVICE_ID_ATTEMPTS = 4


class PairingError(Exception):
    pass


class RelayNotConfiguredError(PairingError):
    def __init__(self) -> None:
        super().__init__(
            "Apollo relay URL is not configured. "
            "Set APOLLO_RELAY_URL or configure relay_url before pairing."
        )


class InvalidPairingCodeError(ValueError):
    pass


class PairingTokenStoreError(ValueError):
    pass


class DeviceNotFoundError(PairingError):
    def __init__(self, selector: str) -> None:
        self.selector = selector
        super().__init__(f"no paired device matching {selector!r}")


class AmbiguousDeviceError(PairingError):
    def __init__(
        self,
        selector: str,
        matches: tuple[credentials_domain.PairedDevice, ...],
    ) -> None:
        self.selector = selector
        self.matches = matches
        ids = ", ".join(device.device_id for device in matches)
        super().__init__(
            f"multiple paired devices match {selector!r}; "
            f"revoke by device ID instead: {ids}"
        )


def _decode_b64url_key(raw: str, field: credentials_domain.KeyField) -> bytes:
    try:
        decoded = base64url.decode(raw)
        credentials_domain.require_key_length(field, decoded)
    except ValueError as exc:
        msg = f"invalid {field.value}: {exc}"
        raise InvalidPairingCodeError(msg) from exc
    return decoded


@dataclasses.dataclass(frozen=True)
class PairingToken:
    challenge_id: str
    pairing_secret: bytes
    created_at: dt.datetime
    expires_at: dt.datetime

    def __post_init__(self) -> None:
        if not self.challenge_id.strip():
            msg = "challenge_id must not be empty"
            raise ValueError(msg)
        credentials_domain.require_key_length(
            credentials_domain.KeyField.PAIRING_PSK,
            self.pairing_secret,
        )
        if self.created_at.tzinfo is None:
            msg = "created_at must be timezone-aware"
            raise ValueError(msg)
        if self.expires_at.tzinfo is None:
            msg = "expires_at must be timezone-aware"
            raise ValueError(msg)
        if self.expires_at <= self.created_at:
            msg = "expires_at must be after created_at"
            raise ValueError(msg)

    def is_expired(self, now: dt.datetime) -> bool:
        return now >= self.expires_at


@dataclasses.dataclass(frozen=True)
class PairingPayload:
    version: int
    relay_url: str
    mailbox_id: str
    public_key: bytes
    pairing_secret: bytes
    challenge_id: str
    relay_password: str | None = dataclasses.field(default=None, repr=False)

    def __post_init__(self) -> None:
        if self.version != PAIRING_CODE_VERSION:
            msg = f"unsupported pairing code version: {self.version}"
            raise InvalidPairingCodeError(msg)
        try:
            normalized_relay = relay_domain.normalize_relay_url(self.relay_url)
        except relay_domain.RelayConfigError as exc:
            raise InvalidPairingCodeError(str(exc)) from exc
        object.__setattr__(self, "relay_url", normalized_relay)
        try:
            credentials_domain.require_key_length(
                credentials_domain.KeyField.PUBLIC_KEY,
                self.public_key,
            )
            credentials_domain.require_key_length(
                credentials_domain.KeyField.PAIRING_PSK,
                self.pairing_secret,
            )
        except credentials_domain.InvalidKeyLengthError as exc:
            raise InvalidPairingCodeError(str(exc)) from exc
        expected_mailbox = credentials_domain.derive_mailbox_id(self.public_key)
        if self.mailbox_id != expected_mailbox:
            msg = "mailbox_id does not match public_key"
            raise InvalidPairingCodeError(msg)
        if not _is_challenge_id(self.challenge_id):
            msg = "invalid challenge_id"
            raise InvalidPairingCodeError(msg)

    def encode_code(self) -> str:
        params = [
            (_PARAM_VERSION, str(self.version)),
            (_PARAM_RELAY, self.relay_url),
            (_PARAM_MAILBOX, self.mailbox_id),
            (_PARAM_PUBLIC_KEY, base64url.encode_nopad(self.public_key)),
            (_PARAM_PSK, base64url.encode_nopad(self.pairing_secret)),
            (_PARAM_CHALLENGE, self.challenge_id),
        ]
        if self.relay_password is not None:
            params.append((_PARAM_RELAY_ACCESS, self.relay_password))
        query = urllib_parse.urlencode(params, quote_via=urllib_parse.quote)
        return f"{PAIRING_URI_SCHEME}://{PAIRING_URI_HOST}?{query}"

    @classmethod
    def decode_code(cls, raw: str) -> PairingPayload:
        trimmed = raw.strip()
        if not trimmed:
            msg = "pairing code must not be empty"
            raise InvalidPairingCodeError(msg)

        parsed = urllib_parse.urlsplit(trimmed)
        if parsed.scheme != PAIRING_URI_SCHEME or parsed.netloc != PAIRING_URI_HOST:
            msg = "pairing code must start with apollo://pair"
            raise InvalidPairingCodeError(msg)
        if parsed.path not in ("", "/") or parsed.fragment:
            msg = "pairing code contains unexpected path or fragment"
            raise InvalidPairingCodeError(msg)

        params = _parse_pairing_query(parsed.query)
        try:
            version = int(params[_PARAM_VERSION])
        except ValueError as exc:
            msg = "pairing code version must be an integer"
            raise InvalidPairingCodeError(msg) from exc

        public_key = _decode_b64url_key(
            params[_PARAM_PUBLIC_KEY],
            credentials_domain.KeyField.PUBLIC_KEY,
        )
        pairing_secret = _decode_b64url_key(
            params[_PARAM_PSK],
            credentials_domain.KeyField.PAIRING_PSK,
        )
        return cls(
            version=version,
            relay_url=params[_PARAM_RELAY],
            mailbox_id=params[_PARAM_MAILBOX],
            public_key=public_key,
            pairing_secret=pairing_secret,
            challenge_id=params[_PARAM_CHALLENGE],
            relay_password=params.get(_PARAM_RELAY_ACCESS),
        )


def _is_challenge_id(raw: str) -> bool:
    try:
        decoded = base64url.decode(raw)
    except ValueError:
        return False
    return (
        len(decoded) == CHALLENGE_ID_BYTE_LENGTH
        and base64url.encode_nopad(decoded) == raw
    )


def _parse_pairing_query(query: str) -> dict[str, str]:
    try:
        raw_params = urllib_parse.parse_qs(
            query,
            strict_parsing=True,
            keep_blank_values=True,
        )
    except ValueError as exc:
        msg = f"malformed pairing code query: {exc}"
        raise InvalidPairingCodeError(msg) from exc

    missing = sorted(_REQUIRED_PARAMS.difference(raw_params))
    if missing:
        msg = f"pairing code missing required parameters: {', '.join(missing)}"
        raise InvalidPairingCodeError(msg)

    result: dict[str, str] = {}
    for key in _REQUIRED_PARAMS | (_OPTIONAL_PARAMS & raw_params.keys()):
        values = raw_params[key]
        if len(values) != 1 or not values[0]:
            msg = f"pairing code parameter '{key}' must have a single non-empty value"
            raise InvalidPairingCodeError(msg)
        result[key] = values[0]
    return result


@dataclasses.dataclass(frozen=True)
class IssuedPairingSession:
    token: PairingToken
    payload: PairingPayload
    public_key_fingerprint: str
    ttl_seconds: int

    @property
    def pairing_code(self) -> str:
        return self.payload.encode_code()


class PairingTokenStore(Protocol):
    def save(self, token: PairingToken) -> None: ...

    def load(self) -> PairingToken | None: ...

    def consume(self, challenge_id: str, now: dt.datetime) -> PairingToken | None: ...


class RandomBytesGenerator(Protocol):
    def token_bytes(self, nbytes: int) -> bytes: ...


class QrCodeRenderer(Protocol):
    def render_terminal(self, data: str) -> str: ...


class _TokenBoundPairHandler:
    def __init__(self, service: PairingService, challenge_id: str) -> None:
        self._service = service
        self._challenge_id = challenge_id

    async def handle_pair(
        self,
        request: rpc_domain.PairRequest,
    ) -> rpc_domain.PairResponse:
        return self._service.complete_pairing(self._challenge_id, request)


class PairingService:
    def __init__(
        self,
        *,
        secrets_service: credentials_domain.SecretsService,
        token_store: PairingTokenStore,
        clock: Callable[[], dt.datetime],
        random_bytes: RandomBytesGenerator,
        relay_resolver: Callable[[], relay_domain.RelayConfig | None],
    ) -> None:
        self._secrets_service = secrets_service
        self._token_store = token_store
        self._clock = clock
        self._random_bytes = random_bytes
        self._relay_resolver = relay_resolver

    def create_pairing_session(
        self,
        *,
        ttl_seconds: int = DEFAULT_PAIRING_TTL_SECONDS,
    ) -> IssuedPairingSession:
        if not MIN_PAIRING_TTL_SECONDS <= ttl_seconds <= MAX_PAIRING_TTL_SECONDS:
            msg = (
                f"ttl_seconds must be between {MIN_PAIRING_TTL_SECONDS} "
                f"and {MAX_PAIRING_TTL_SECONDS}, got {ttl_seconds}"
            )
            raise ValueError(msg)

        relay = self._relay_resolver()
        if relay is None:
            raise RelayNotConfiguredError

        keypair = self._secrets_service.ensure_identity()
        now = self._clock()
        token = PairingToken(
            challenge_id=base64url.encode_nopad(
                self._random_bytes.token_bytes(CHALLENGE_ID_BYTE_LENGTH),
            ),
            pairing_secret=self._random_bytes.token_bytes(
                credentials_domain.KEY_BYTE_LENGTH,
            ),
            created_at=now,
            expires_at=now + dt.timedelta(seconds=ttl_seconds),
        )
        self._token_store.save(token)

        payload = PairingPayload(
            version=PAIRING_CODE_VERSION,
            relay_url=relay.relay_url,
            mailbox_id=keypair.mailbox_id,
            public_key=keypair.public_key,
            pairing_secret=token.pairing_secret,
            challenge_id=token.challenge_id,
            relay_password=relay.relay_password,
        )
        return IssuedPairingSession(
            token=token,
            payload=payload,
            public_key_fingerprint=keypair.fingerprint,
            ttl_seconds=ttl_seconds,
        )

    def active_token(self) -> PairingToken | None:
        token = self._token_store.load()
        if token is None or token.is_expired(self._clock()):
            return None
        return token

    def active_challenge(self) -> rpc_domain.ActivePairingChallenge | None:
        token = self.active_token()
        if token is None:
            return None
        return rpc_domain.ActivePairingChallenge(
            challenge_id=token.challenge_id,
            psk=token.pairing_secret,
            pair_handler=_TokenBoundPairHandler(self, token.challenge_id),
        )

    def complete_pairing(
        self,
        challenge_id: str,
        request: rpc_domain.PairRequest,
    ) -> rpc_domain.PairResponse:
        now = self._clock()
        consumed = self._token_store.consume(challenge_id, now)
        if consumed is None:
            msg = "pairing code is expired or already used"
            raise rpc_domain.PairingUnavailableError(msg)

        device_secret = self._random_bytes.token_bytes(
            credentials_domain.KEY_BYTE_LENGTH,
        )
        preview_key = self._random_bytes.token_bytes(
            credentials_domain.KEY_BYTE_LENGTH,
        )
        device = self._persist_new_device(
            name=request.device_name,
            device_secret=device_secret,
            preview_key=preview_key,
            paired_at=now,
        )
        return rpc_domain.PairResponse(
            device_id=device.device_id,
            device_secret=base64url.encode_padded(device_secret),
            preview_key=base64url.encode_padded(preview_key),
        )

    def list_devices(self) -> tuple[credentials_domain.PairedDevice, ...]:
        return self._secrets_service.list_devices()

    def revoke_device(self, selector: str) -> credentials_domain.PairedDevice:
        normalized = selector.strip()
        if not normalized:
            raise DeviceNotFoundError(selector)

        devices = self._secrets_service.list_devices()
        matched = _match_device(devices, normalized)
        if matched is None:
            raise DeviceNotFoundError(normalized)

        self._secrets_service.revoke_device(matched.device_id)
        return matched

    def _persist_new_device(
        self,
        *,
        name: str,
        device_secret: bytes,
        preview_key: bytes,
        paired_at: dt.datetime,
    ) -> credentials_domain.PairedDevice:
        for _ in range(_MAX_DEVICE_ID_ATTEMPTS):
            device_id = base64url.encode_nopad(
                self._random_bytes.token_bytes(DEVICE_ID_BYTE_LENGTH),
            )
            device = credentials_domain.PairedDevice(
                device_id=device_id,
                name=name,
                shared_secret=device_secret,
                preview_key=preview_key,
                paired_at=paired_at,
                last_seen_at=paired_at,
            )
            try:
                self._secrets_service.add_device(device)
            except credentials_domain.DuplicateDeviceError:
                continue
            return device
        msg = "failed to allocate a unique device_id"
        raise PairingError(msg)


def _unique_match(
    matches: tuple[credentials_domain.PairedDevice, ...],
    selector: str,
) -> credentials_domain.PairedDevice | None:
    if not matches:
        return None
    if len(matches) == 1:
        return matches[0]
    raise AmbiguousDeviceError(selector, matches)


def _match_device(
    devices: tuple[credentials_domain.PairedDevice, ...],
    selector: str,
) -> credentials_domain.PairedDevice | None:
    for device in devices:
        if device.device_id == selector:
            return device

    exact = _unique_match(
        tuple(device for device in devices if device.name == selector),
        selector,
    )
    if exact is not None:
        return exact

    lowered = selector.casefold()
    return _unique_match(
        tuple(device for device in devices if device.name.casefold() == lowered),
        selector,
    )
