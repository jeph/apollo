from __future__ import annotations

from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from apollo_plugin.credentials import domain


class MemorySecretsRepository:
    def __init__(self, bundle: domain.SecretsBundle | None = None) -> None:
        self.bundle = bundle
        self.save_count = 0

    def load(self) -> domain.SecretsBundle | None:
        return self.bundle

    def save(self, bundle: domain.SecretsBundle) -> None:
        self.bundle = bundle
        self.save_count += 1
