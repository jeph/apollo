from __future__ import annotations

import dataclasses
import json
import sys
from typing import TYPE_CHECKING, Any, Protocol, TextIO

from apollo_plugin.pairing import domain as pairing_domain

if TYPE_CHECKING:
    import argparse
    from collections.abc import Callable

    from apollo_plugin.credentials import domain as credentials_domain


@dataclasses.dataclass(frozen=True)
class CliStreams:
    stdout: TextIO | None = None
    stderr: TextIO | None = None

    def write_stdout(self, text: str) -> None:
        stream = self.stdout if self.stdout is not None else sys.stdout
        stream.write(text)

    def write_stderr(self, text: str) -> None:
        stream = self.stderr if self.stderr is not None else sys.stderr
        stream.write(text)


DEFAULT_CLI_STREAMS = CliStreams()


class PairingCliController(Protocol):
    def create_pairing_session(
        self,
        *,
        ttl_seconds: int = pairing_domain.DEFAULT_PAIRING_TTL_SECONDS,
    ) -> pairing_domain.IssuedPairingSession: ...

    def list_devices(self) -> tuple[credentials_domain.PairedDevice, ...]: ...

    def revoke_device(self, selector: str) -> credentials_domain.PairedDevice: ...


def format_pair_text(
    session: pairing_domain.IssuedPairingSession,
    qr_art: str,
) -> str:
    ttl_display = _format_ttl(session.ttl_seconds)
    lines = [
        "Scan this QR code in the Apollo app:",
        "",
        qr_art.rstrip("\n"),
        "",
        "Or paste this pairing code:",
        session.pairing_code,
        "",
        f"Relay: {session.payload.relay_url}",
        f"Mailbox ID: {session.payload.mailbox_id}",
        f"Key fingerprint: {session.public_key_fingerprint}",
        f"Expires in {ttl_display} (at {session.token.expires_at.isoformat()})",
    ]
    return "\n".join(lines) + "\n"


def format_pair_json(session: pairing_domain.IssuedPairingSession) -> str:
    payload: dict[str, Any] = {
        "pairing_code": session.pairing_code,
        "relay_url": session.payload.relay_url,
        "mailbox_id": session.payload.mailbox_id,
        "public_key_fingerprint": session.public_key_fingerprint,
        "expires_at": session.token.expires_at.isoformat(),
        "ttl_seconds": session.ttl_seconds,
    }
    return json.dumps(payload, indent=2) + "\n"


def format_devices_text(
    devices: tuple[credentials_domain.PairedDevice, ...],
) -> str:
    if not devices:
        return "No paired devices. Run 'hermes apollo pair' to pair a phone.\n"

    lines: list[str] = []
    for device in devices:
        last_seen = (
            device.last_seen_at.isoformat()
            if device.last_seen_at is not None
            else "never"
        )
        lines.append(
            f"{device.name}  (id: {device.device_id}, "
            f"paired: {device.paired_at.isoformat()}, "
            f"last seen: {last_seen})"
        )
    return "\n".join(lines) + "\n"


def format_devices_json(
    devices: tuple[credentials_domain.PairedDevice, ...],
) -> str:
    payload: dict[str, Any] = {
        "devices": [
            {
                "device_id": device.device_id,
                "name": device.name,
                "paired_at": device.paired_at.isoformat(),
                "last_seen_at": (
                    device.last_seen_at.isoformat()
                    if device.last_seen_at is not None
                    else None
                ),
            }
            for device in devices
        ],
    }
    return json.dumps(payload, indent=2) + "\n"


def format_revoke_text(device: credentials_domain.PairedDevice) -> str:
    return f"Revoked '{device.name}' (id: {device.device_id}).\n"


def format_revoke_json(device: credentials_domain.PairedDevice) -> str:
    payload: dict[str, Any] = {
        "revoked": True,
        "device_id": device.device_id,
        "name": device.name,
    }
    return json.dumps(payload, indent=2) + "\n"


def register_pairing_subcommands(
    subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
    controller_factory: Callable[[], PairingCliController],
    qr_renderer: pairing_domain.QrCodeRenderer,
    *,
    streams: CliStreams = DEFAULT_CLI_STREAMS,
) -> None:
    _register_pair_subcommand(subparsers, controller_factory, qr_renderer, streams)
    _register_devices_subcommand(subparsers, controller_factory, streams)
    _register_revoke_subcommand(subparsers, controller_factory, streams)


def _register_pair_subcommand(
    subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
    controller_factory: Callable[[], PairingCliController],
    qr_renderer: pairing_domain.QrCodeRenderer,
    streams: CliStreams,
) -> None:
    pair_parser = subparsers.add_parser(
        "pair",
        help="Generate a one-time QR code and pairing code for a mobile device",
    )
    pair_parser.add_argument(
        "--ttl",
        type=int,
        default=pairing_domain.DEFAULT_PAIRING_TTL_SECONDS,
        help=(
            "Pairing code lifetime in seconds "
            f"({pairing_domain.MIN_PAIRING_TTL_SECONDS}-"
            f"{pairing_domain.MAX_PAIRING_TTL_SECONDS}, "
            f"default {pairing_domain.DEFAULT_PAIRING_TTL_SECONDS})"
        ),
    )
    pair_parser.add_argument(
        "--json",
        action="store_true",
        dest="as_json",
        help="Emit pairing details as JSON",
    )
    pair_parser.set_defaults(
        func=lambda args: run_pair_command(
            controller_factory(),
            qr_renderer,
            ttl_seconds=int(args.ttl),
            as_json=bool(args.as_json),
            streams=streams,
        )
    )


def _register_devices_subcommand(
    subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
    controller_factory: Callable[[], PairingCliController],
    streams: CliStreams,
) -> None:
    devices_parser = subparsers.add_parser(
        "devices",
        help="List paired mobile devices",
    )
    devices_parser.add_argument(
        "--json",
        action="store_true",
        dest="as_json",
        help="Emit paired devices as JSON",
    )
    devices_parser.set_defaults(
        func=lambda args: run_devices_command(
            controller_factory(),
            as_json=bool(args.as_json),
            streams=streams,
        )
    )


def _register_revoke_subcommand(
    subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
    controller_factory: Callable[[], PairingCliController],
    streams: CliStreams,
) -> None:
    revoke_parser = subparsers.add_parser(
        "revoke",
        help="Revoke a paired mobile device by name or device ID",
    )
    revoke_parser.add_argument(
        "phone",
        help="Device name or device ID to revoke",
    )
    revoke_parser.add_argument(
        "--json",
        action="store_true",
        dest="as_json",
        help="Emit revocation result as JSON",
    )
    revoke_parser.set_defaults(
        func=lambda args: run_revoke_command(
            controller_factory(),
            str(args.phone),
            as_json=bool(args.as_json),
            streams=streams,
        )
    )


def run_pair_command(
    controller: PairingCliController,
    qr_renderer: pairing_domain.QrCodeRenderer,
    *,
    ttl_seconds: int = pairing_domain.DEFAULT_PAIRING_TTL_SECONDS,
    as_json: bool = False,
    streams: CliStreams = DEFAULT_CLI_STREAMS,
) -> int:
    try:
        session = controller.create_pairing_session(ttl_seconds=ttl_seconds)
    except (pairing_domain.PairingError, ValueError) as exc:
        streams.write_stderr(f"Error: {exc}\n")
        return 1

    if as_json:
        streams.write_stdout(format_pair_json(session))
        return 0

    qr_art = qr_renderer.render_terminal(session.pairing_code)
    streams.write_stdout(format_pair_text(session, qr_art))
    return 0


def run_devices_command(
    controller: PairingCliController,
    *,
    as_json: bool = False,
    streams: CliStreams = DEFAULT_CLI_STREAMS,
) -> int:
    devices = controller.list_devices()
    rendered = format_devices_json(devices) if as_json else format_devices_text(devices)
    streams.write_stdout(rendered)
    return 0


def run_revoke_command(
    controller: PairingCliController,
    phone: str,
    *,
    as_json: bool = False,
    streams: CliStreams = DEFAULT_CLI_STREAMS,
) -> int:
    try:
        device = controller.revoke_device(phone)
    except pairing_domain.PairingError as exc:
        streams.write_stderr(f"Error: {exc}\n")
        return 1

    rendered = format_revoke_json(device) if as_json else format_revoke_text(device)
    streams.write_stdout(rendered)
    return 0


def _format_ttl(ttl_seconds: int) -> str:
    if ttl_seconds % 60 == 0:
        minutes = ttl_seconds // 60
        unit = "minute" if minutes == 1 else "minutes"
        return f"{minutes} {unit}"
    return f"{ttl_seconds} seconds"
