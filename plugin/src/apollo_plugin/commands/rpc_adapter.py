from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_plugin.rpc import domain as rpc_domain

if TYPE_CHECKING:
    from apollo_plugin.commands import domain as commands_domain


class CommandsRpcAdapter:
    def __init__(
        self,
        *,
        command_service: commands_domain.CommandRegistryService,
    ) -> None:
        self._command_service = command_service

    async def handle_commands(
        self,
        request: rpc_domain.CommandsRequest,
    ) -> rpc_domain.CommandsResponse:
        del request
        commands = self._command_service.list_commands()
        return rpc_domain.CommandsResponse(
            commands=tuple(
                rpc_domain.SlashCommand(
                    name=command.name,
                    description=command.description,
                    aliases=command.aliases,
                    args_hint=command.args_hint,
                    category=command.category,
                    subcommands=command.subcommands,
                )
                for command in commands
            ),
        )
