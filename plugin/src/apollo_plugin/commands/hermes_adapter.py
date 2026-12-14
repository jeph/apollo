from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.commands import domain as commands_domain

if TYPE_CHECKING:
    from collections.abc import Callable, Iterable, Sequence

_PLUGIN_CATEGORY_KEY = "Plugins"


class Command(Protocol):
    @property
    def name(self) -> str: ...

    @property
    def category(self) -> str: ...

    @property
    def args_hint(self) -> str: ...

    @property
    def aliases(self) -> tuple[str, ...]: ...

    @property
    def subcommands(self) -> tuple[str, ...]: ...

    def describe(self) -> str: ...


@dataclasses.dataclass(frozen=True)
class HermesCommandSymbols:
    command_registry: Sequence[Command]
    is_gateway_available: Callable[[object, set[str] | None], bool]
    resolve_config_gates: Callable[[], set[str]]
    iter_plugin_command_entries: Callable[[], Iterable[tuple[str, str, str]]]
    category_label: Callable[[str], str]


class HermesCommandRegistryAdapter:
    def __init__(self, *, symbols: HermesCommandSymbols) -> None:
        self._symbols = symbols

    def list_commands(self) -> tuple[commands_domain.SlashCommand, ...]:
        symbols = self._symbols
        config_overrides = self._safe_resolve_config_gates(symbols)
        commands: list[commands_domain.SlashCommand] = []

        for cmd in symbols.command_registry:
            if not symbols.is_gateway_available(cmd, config_overrides):
                continue
            name = cmd.name.strip()
            description = cmd.describe().strip()
            if not name or not description:
                continue
            raw_category = cmd.category.strip()
            category = (
                self._safe_category_label(symbols, raw_category)
                if raw_category
                else None
            )
            args_hint = cmd.args_hint.strip() or None
            commands.append(
                commands_domain.SlashCommand(
                    name=name,
                    description=description,
                    aliases=cmd.aliases,
                    args_hint=args_hint,
                    category=category,
                    subcommands=cmd.subcommands,
                ),
            )

        plugin_category = self._safe_category_label(symbols, _PLUGIN_CATEGORY_KEY)
        for plugin_name, plugin_desc, plugin_args in self._safe_plugin_entries(symbols):
            cleaned_name = plugin_name.strip()
            cleaned_desc = plugin_desc.strip()
            if not cleaned_name or not cleaned_desc:
                continue
            commands.append(
                commands_domain.SlashCommand(
                    name=cleaned_name,
                    description=cleaned_desc,
                    args_hint=plugin_args.strip() or None,
                    category=plugin_category,
                ),
            )

        return tuple(commands)

    def _safe_resolve_config_gates(
        self,
        symbols: HermesCommandSymbols,
    ) -> set[str]:
        try:
            return set(symbols.resolve_config_gates())
        except (AttributeError, KeyError, LookupError, RuntimeError, TypeError):
            return set()

    def _safe_category_label(
        self,
        symbols: HermesCommandSymbols,
        category: str,
    ) -> str:
        try:
            rendered = symbols.category_label(category)
        except (AttributeError, KeyError, LookupError, RuntimeError, TypeError):
            return category
        return rendered.strip() or category

    def _safe_plugin_entries(
        self,
        symbols: HermesCommandSymbols,
    ) -> tuple[tuple[str, str, str], ...]:
        try:
            return tuple(symbols.iter_plugin_command_entries())
        except (AttributeError, KeyError, LookupError, RuntimeError, TypeError):
            return ()
