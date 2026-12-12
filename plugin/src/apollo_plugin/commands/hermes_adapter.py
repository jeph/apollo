from __future__ import annotations

import dataclasses
import importlib
from typing import TYPE_CHECKING, Any

from apollo_plugin.commands import domain as commands_domain

if TYPE_CHECKING:
    from collections.abc import Callable, Iterable, Sequence

_PLUGIN_CATEGORY_KEY = "Plugins"


@dataclasses.dataclass(frozen=True)
class HermesCommandSymbols:
    command_registry: Sequence[object]
    is_gateway_available: Callable[[object, set[str] | None], bool]
    resolve_config_gates: Callable[[], set[str]]
    iter_plugin_command_entries: Callable[[], Iterable[tuple[str, str, str]]]
    category_label: Callable[[str], str]


def _load_hermes_command_symbols() -> HermesCommandSymbols:
    commands_mod: Any = importlib.import_module("hermes_cli.commands")
    return HermesCommandSymbols(
        command_registry=commands_mod.COMMAND_REGISTRY,
        is_gateway_available=commands_mod._is_gateway_available,  # noqa: SLF001  # Hermes only exposes private command-registry helpers
        resolve_config_gates=commands_mod._resolve_config_gates,  # noqa: SLF001  # Hermes only exposes private command-registry helpers
        iter_plugin_command_entries=commands_mod._iter_plugin_command_entries,  # noqa: SLF001  # Hermes only exposes private command-registry helpers
        category_label=commands_mod.category_label,
    )


def _describe_command(cmd: object) -> str:
    describe_fn = getattr(cmd, "describe", None)
    rendered: object = describe_fn() if callable(describe_fn) else None
    if isinstance(rendered, str) and rendered.strip():
        return rendered.strip()
    fallback = getattr(cmd, "description", "")
    return str(fallback).strip() if fallback is not None else ""


def _extract_string_tuple(raw: object) -> tuple[str, ...]:
    if not isinstance(raw, (list, tuple)):
        return ()
    return tuple(str(item) for item in raw if isinstance(item, str) and item.strip())


class HermesCommandRegistryAdapter:
    def __init__(
        self,
        *,
        symbols: HermesCommandSymbols | None = None,
    ) -> None:
        self._symbols = symbols

    def _get_symbols(self) -> HermesCommandSymbols:
        if self._symbols is None:
            self._symbols = _load_hermes_command_symbols()
        return self._symbols

    def list_commands(self) -> tuple[commands_domain.SlashCommand, ...]:
        symbols = self._get_symbols()
        config_overrides = self._safe_resolve_config_gates(symbols)
        commands: list[commands_domain.SlashCommand] = []

        for cmd in symbols.command_registry:
            if not symbols.is_gateway_available(cmd, config_overrides):
                continue
            name = str(getattr(cmd, "name", "") or "").strip()
            description = _describe_command(cmd)
            if not name or not description:
                continue
            raw_category = str(getattr(cmd, "category", "") or "").strip()
            category = (
                self._safe_category_label(symbols, raw_category)
                if raw_category
                else None
            )
            raw_args_hint = getattr(cmd, "args_hint", "")
            args_hint = (
                raw_args_hint.strip()
                if isinstance(raw_args_hint, str) and raw_args_hint.strip()
                else None
            )
            commands.append(
                commands_domain.SlashCommand(
                    name=name,
                    description=description,
                    aliases=_extract_string_tuple(getattr(cmd, "aliases", ())),
                    args_hint=args_hint,
                    category=category,
                    subcommands=_extract_string_tuple(getattr(cmd, "subcommands", ())),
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
