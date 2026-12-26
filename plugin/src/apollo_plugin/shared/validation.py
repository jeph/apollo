from __future__ import annotations

import contextlib
from typing import TYPE_CHECKING

import pydantic

if TYPE_CHECKING:
    from collections.abc import Generator


@contextlib.contextmanager
def hidden_input() -> Generator[None, None, None]:
    try:
        yield
    except pydantic.ValidationError as exc:
        problems = exc.errors(
            include_url=False, include_context=False, include_input=False
        )
        msg = f"invalid {exc.title}: {problems}"
        raise ValueError(msg) from None
