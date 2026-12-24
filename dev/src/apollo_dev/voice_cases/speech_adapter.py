from __future__ import annotations

import pathlib
import subprocess
import tempfile
import wave
from typing import TYPE_CHECKING

from apollo_dev.voice_cases import performance

if TYPE_CHECKING:
    from collections.abc import Iterable, Mapping

SAMPLE_RATE = 48_000
_SAY = "/usr/bin/say"


def speak(texts: Iterable[str], speaker: str) -> Mapping[str, bytes]:
    if not _knows(speaker):
        msg = f"macOS has no voice called {speaker}. See them with: say -v '?'"
        raise performance.CallFailedError(msg)
    with tempfile.TemporaryDirectory() as folder:
        path = pathlib.Path(folder, "speech.wav")
        return {text: _speak(text, speaker, path) for text in dict.fromkeys(texts)}


def _knows(speaker: str) -> bool:
    try:
        voices = subprocess.run(  # noqa: S603 -- fixed command
            [_SAY, "--voice=?"], check=True, capture_output=True, encoding="utf-8"
        ).stdout
    except (OSError, subprocess.CalledProcessError) as error:
        msg = f"Speech needs macOS: {error}"
        raise performance.CallFailedError(msg) from error
    return any(line.startswith(f"{speaker} ") for line in voices.splitlines())


def _speak(text: str, speaker: str, path: pathlib.Path) -> bytes:
    command = [
        _SAY,
        f"--voice={speaker}",
        f"--output-file={path}",
        f"--data-format=LEI16@{SAMPLE_RATE}",
        "--",
        text,
    ]
    try:
        subprocess.run(command, check=True)  # noqa: S603 -- fixed command, text after --
        with wave.open(str(path)) as speech:
            return bytes(speech.readframes(speech.getnframes()))
    except (OSError, EOFError, wave.Error, subprocess.CalledProcessError) as error:
        msg = f"macOS could not speak as {speaker}: {error}"
        raise performance.CallFailedError(msg) from error
