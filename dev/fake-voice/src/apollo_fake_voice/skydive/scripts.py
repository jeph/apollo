from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from apollo_fake_voice.calls import scripts


@dataclasses.dataclass(frozen=True)
class Script:
    refusal: scripts.Refusal | None = None


DEFAULT_SCRIPT = Script()
