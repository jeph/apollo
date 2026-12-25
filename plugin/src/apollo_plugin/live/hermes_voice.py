from __future__ import annotations

import importlib
from typing import Any


def read_instructions() -> str | None:
    hermes: Any = importlib.import_module("hermes_cli.config")
    config: object = hermes.load_config_readonly()
    match config:
        case {"voice": {"instructions": str(instructions)}}:
            return instructions.strip() or None
        case _:
            return None
