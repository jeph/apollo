from __future__ import annotations

import json
import sys
from typing import TYPE_CHECKING, Any, Protocol, TextIO

if TYPE_CHECKING:
    import argparse
    from collections.abc import Callable

    from apollo_plugin.status import domain as status_domain


class StatusReporter(Protocol):
    def collect_status(self) -> status_domain.ApolloStatusReport: ...


def format_status_text(report: status_domain.ApolloStatusReport) -> str:
    lines = [
        f"Relay: {report.relay_url or '(not configured)'}",
        f"Connection: {report.connection_state.value}",
        f"Gateway running: {'yes' if report.gateway_running else 'no'}",
        f"Mailbox ID: {report.mailbox_id or '(not initialized)'}",
        f"Key fingerprint: {report.public_key_fingerprint or '(not initialized)'}",
        f"Paired devices: {report.paired_device_count}",
        f"Active sessions: {report.active_sessions}",
    ]
    if report.connected_at is not None:
        lines.append(f"Connected since: {report.connected_at.isoformat()}")
    if report.last_error is not None:
        lines.append(f"Last error: {report.last_error}")
    return "\n".join(lines) + "\n"


def format_status_json(report: status_domain.ApolloStatusReport) -> str:
    payload: dict[str, Any] = {
        "configured": report.configured,
        "relay_url": report.relay_url,
        "mailbox_id": report.mailbox_id,
        "public_key_fingerprint": report.public_key_fingerprint,
        "connection_state": report.connection_state.value,
        "gateway_running": report.gateway_running,
        "active_sessions": report.active_sessions,
        "paired_device_count": report.paired_device_count,
        "connected_at": (
            report.connected_at.isoformat() if report.connected_at is not None else None
        ),
        "last_error": report.last_error,
    }
    return json.dumps(payload, indent=2) + "\n"


def configure_apollo_parser(
    parser: argparse.ArgumentParser,
    reporter_factory: Callable[[], StatusReporter],
    *,
    output: TextIO | None = None,
) -> None:
    subparsers = parser.add_subparsers(dest="apollo_command")

    status_parser = subparsers.add_parser(
        "status",
        help="Show Apollo relay connection and identity status",
    )
    status_parser.add_argument(
        "--json",
        action="store_true",
        dest="as_json",
        help="Emit status as JSON",
    )
    status_parser.set_defaults(
        func=lambda args: run_status_command(
            reporter_factory(),
            as_json=bool(getattr(args, "as_json", False)),
            output=output,
        )
    )

    parser.set_defaults(func=lambda _args: _print_help(parser))


def run_status_command(
    reporter: StatusReporter,
    *,
    as_json: bool = False,
    output: TextIO | None = None,
) -> int:
    stream = output if output is not None else sys.stdout
    report = reporter.collect_status()
    rendered = format_status_json(report) if as_json else format_status_text(report)
    stream.write(rendered)
    return 0


def _print_help(parser: argparse.ArgumentParser) -> int:
    parser.print_help()
    return 0
