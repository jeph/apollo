from __future__ import annotations

import subprocess
from typing import IO, TYPE_CHECKING

if TYPE_CHECKING:
    import pathlib


class CommandError(RuntimeError):
    pass


def run(
    argv: list[str],
    *,
    timeout_seconds: float,
    env: dict[str, str] | None = None,
    cwd: pathlib.Path | None = None,
    stdout: IO[bytes] | int = subprocess.PIPE,
) -> subprocess.CompletedProcess[bytes]:
    try:
        return subprocess.run(  # noqa: S603 -- argv is built here, without a shell
            argv,
            check=False,
            stdin=subprocess.DEVNULL,
            stdout=stdout,
            stderr=subprocess.PIPE,
            timeout=timeout_seconds,
            env=env,
            cwd=cwd,
        )
    except subprocess.TimeoutExpired as error:
        msg = f"{' '.join(argv)} took longer than {timeout_seconds:.0f} s."
        raise CommandError(msg) from error
    except OSError as error:
        msg = f"Could not run {argv[0]!r}: {error}"
        raise CommandError(msg) from error


def failure_text(completed: subprocess.CompletedProcess[bytes]) -> str:
    output = completed.stderr.strip() or (completed.stdout or b"").strip()
    return output.decode(errors="replace") or f"exit code {completed.returncode}"
