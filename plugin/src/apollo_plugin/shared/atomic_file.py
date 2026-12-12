from __future__ import annotations

import contextlib
import fcntl
import os
import tempfile
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Generator

PRIVATE_DIR_MODE = 0o700
PRIVATE_FILE_MODE = 0o600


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


@contextlib.contextmanager
def file_lock(
    lock_path: pathlib.Path,
    *,
    dir_mode: int = PRIVATE_DIR_MODE,
    file_mode: int = PRIVATE_FILE_MODE,
) -> Generator[None]:
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    lock_path.parent.chmod(dir_mode)
    fd = os.open(
        lock_path,
        os.O_CREAT | os.O_RDWR,
        file_mode,
    )
    try:
        os.fchmod(fd, file_mode)
        fcntl.flock(fd, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(fd, fcntl.LOCK_UN)
    finally:
        os.close(fd)
