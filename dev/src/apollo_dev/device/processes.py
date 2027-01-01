from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev import commands
from apollo_dev.device import domain

if TYPE_CHECKING:
    import pathlib
    import subprocess


def run(
    argv: list[str],
    *,
    timeout_seconds: float,
    env: dict[str, str] | None = None,
    cwd: pathlib.Path | None = None,
) -> subprocess.CompletedProcess[bytes]:
    try:
        return commands.run(argv, timeout_seconds=timeout_seconds, env=env, cwd=cwd)
    except commands.CommandError as error:
        raise domain.DeviceError(str(error)) from error
