from __future__ import annotations

import shlex
from typing import TYPE_CHECKING

from apollo_dev.device import processes
from apollo_dev.live_scenes import app_preferences

if TYPE_CHECKING:
    import pathlib


def _run(command: str, folder: pathlib.Path) -> None:
    script = f"cd {shlex.quote(str(folder))} && {command}"
    processes.run(["/bin/sh", "-c", script], timeout_seconds=10)


def test_should_add_a_flag_after_the_ones_the_app_stored(
    tmp_path: pathlib.Path,
) -> None:
    _run(app_preferences.app_command("a.b", value=True), tmp_path)
    _run(app_preferences.app_command("a.b", value=False), tmp_path)

    stored = (tmp_path / app_preferences.APP_FILE).read_bytes()

    assert stored == b"\n\x09\n\x03a.b\x12\x02\x08\x01\n\x09\n\x03a.b\x12\x02\x08\x00"
