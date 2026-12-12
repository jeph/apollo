from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_plugin.pairing import cli_adapter as pairing_cli
from apollo_plugin.status import cli_adapter as status_cli

if TYPE_CHECKING:
    import argparse
    from collections.abc import Callable

    from apollo_plugin.pairing import domain as pairing_domain


def configure_apollo_parser(
    parser: argparse.ArgumentParser,
    *,
    status_reporter_factory: Callable[[], status_cli.StatusReporter],
    pairing_controller_factory: Callable[[], pairing_cli.PairingCliController],
    qr_renderer: pairing_domain.QrCodeRenderer,
    streams: pairing_cli.CliStreams = pairing_cli.DEFAULT_CLI_STREAMS,
) -> None:
    subparsers = parser.add_subparsers(dest="apollo_command")
    status_cli.register_status_subcommand(
        subparsers,
        status_reporter_factory,
        output=streams.stdout,
    )
    pairing_cli.register_pairing_subcommands(
        subparsers,
        pairing_controller_factory,
        qr_renderer,
        streams=streams,
    )
    parser.set_defaults(func=lambda _args: _print_help(parser))


def _print_help(parser: argparse.ArgumentParser) -> int:
    parser.print_help()
    return 0
