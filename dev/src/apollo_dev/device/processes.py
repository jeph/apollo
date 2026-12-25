from __future__ import annotations

import subprocess

from apollo_dev.device import domain


def run(
    argv: list[str],
    *,
    timeout_seconds: float,
    env: dict[str, str] | None = None,
) -> subprocess.CompletedProcess[bytes]:
    try:
        return subprocess.run(  # noqa: S603 -- argv is built here, without a shell
            argv,
            check=False,
            capture_output=True,
            stdin=subprocess.DEVNULL,
            timeout=timeout_seconds,
            env=env,
        )
    except subprocess.TimeoutExpired as error:
        msg = f"{' '.join(argv)} took longer than {timeout_seconds:.0f} s."
        raise domain.DeviceError(msg) from error
    except OSError as error:
        msg = f"Could not run {argv[0]!r}: {error}"
        raise domain.DeviceError(msg) from error


def failure_text(completed: subprocess.CompletedProcess[bytes]) -> str:
    output = completed.stderr.strip() or completed.stdout.strip()
    return output.decode(errors="replace") or f"exit code {completed.returncode}"
