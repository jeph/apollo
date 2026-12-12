from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.shared import text

if TYPE_CHECKING:
    from collections.abc import Sequence


@dataclasses.dataclass(frozen=True)
class SlashCommand:
    name: str
    description: str
    aliases: tuple[str, ...] = ()
    args_hint: str | None = None
    category: str | None = None
    subcommands: tuple[str, ...] = ()


class CommandCatalogProvider(Protocol):
    def list_commands(self) -> Sequence[SlashCommand]: ...


def normalize_command_name(raw: str) -> str:
    stripped = raw.strip()
    if stripped.startswith("/"):
        stripped = stripped[1:].strip()
    return stripped.casefold()


def _normalize_unique_tokens(
    values: Sequence[str],
    *,
    exclude: set[str] | None = None,
) -> tuple[str, ...]:
    seen = set(exclude) if exclude is not None else set()
    result: list[str] = []
    for raw in values:
        token = normalize_command_name(raw)
        if not token or token in seen:
            continue
        seen.add(token)
        result.append(token)
    return tuple(result)


class CommandRegistryService:
    def __init__(self, *, catalog: CommandCatalogProvider) -> None:
        self._catalog = catalog

    def list_commands(self) -> tuple[SlashCommand, ...]:
        seen_names: set[str] = set()
        normalized: list[SlashCommand] = []
        for raw in self._catalog.list_commands():
            name = normalize_command_name(raw.name)
            if not name or name in seen_names:
                continue
            description = raw.description.strip()
            if not description:
                continue
            seen_names.add(name)
            aliases = _normalize_unique_tokens(raw.aliases, exclude={name})
            subcommands = _normalize_unique_tokens(raw.subcommands)
            normalized.append(
                SlashCommand(
                    name=name,
                    description=description,
                    aliases=aliases,
                    args_hint=text.normalize_optional_text(raw.args_hint),
                    category=text.normalize_optional_text(raw.category),
                    subcommands=subcommands,
                ),
            )
        return tuple(normalized)
