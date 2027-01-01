from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    import pathlib


def require_folder(output: pathlib.Path) -> None:
    if not output.parent.is_dir():
        msg = f"No folder at {str(output.parent)!r} to save into."
        raise stack_domain.InvalidArgumentError(msg)
