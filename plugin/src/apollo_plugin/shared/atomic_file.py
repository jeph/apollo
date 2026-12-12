from __future__ import annotations

import os
import tempfile
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    import pathlib


def write_text_atomic(
    path: pathlib.Path,
    content: str,
    *,
    dir_mode: int | None = None,
    file_mode: int | None = None,
    fsync_file: bool = False,
) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if dir_mode is not None:
        path.parent.chmod(dir_mode)

    temp_fd, temp_name = tempfile.mkstemp(
        prefix=f".{path.name}.",
        suffix=".tmp",
        dir=path.parent,
    )
    temp_path = path.parent / temp_name
    try:
        if file_mode is not None:
            os.fchmod(temp_fd, file_mode)
        with os.fdopen(temp_fd, "w", encoding="utf-8") as handle:
            handle.write(content)
            handle.flush()
            if fsync_file:
                os.fsync(handle.fileno())
        temp_path.replace(path)
        if file_mode is not None:
            path.chmod(file_mode)
    except BaseException:
        if temp_path.exists():
            temp_path.unlink()
        raise
