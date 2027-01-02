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


def test_should_forget_only_the_named_text(tmp_path: pathlib.Path) -> None:
    stored = tmp_path / app_preferences.ASSISTANT_FILE
    stored.parent.mkdir()
    stored.write_text(
        '<map><string name="a.name">Jarvis</string>'
        '<string name="a.other">kept</string></map>'
    )

    _run(app_preferences.forget_assistant_text_command("a.name"), tmp_path)

    assert stored.read_text() == '<map><string name="a.other">kept</string></map>'


def test_should_add_a_flag_after_the_ones_the_app_stored(
    tmp_path: pathlib.Path,
) -> None:
    _run(app_preferences.app_command("a.b", value=True), tmp_path)
    _run(app_preferences.app_command("a.b", value=False), tmp_path)

    stored = (tmp_path / app_preferences.APP_FILE).read_bytes()

    assert stored == b"\n\x09\n\x03a.b\x12\x02\x08\x01\n\x09\n\x03a.b\x12\x02\x08\x00"


def test_should_bring_back_the_settings_from_before_an_interrupted_run(
    tmp_path: pathlib.Path,
) -> None:
    stored = tmp_path / app_preferences.ASSISTANT_FILE
    stored.parent.mkdir()
    (tmp_path / "files").mkdir()
    stored.write_text("before")
    backup = "files/before.xml"

    _run(app_preferences.back_up_command(backup), tmp_path)
    stored.write_text("interrupted")
    _run(app_preferences.back_up_command(backup), tmp_path)
    _run(app_preferences.restore_command(backup), tmp_path)

    assert stored.read_text() == "before"
    assert not (tmp_path / backup).exists()
