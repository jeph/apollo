from __future__ import annotations

import array
import io
import wave

_LOUDEST = 32_768


def loudest_since(recorded: bytes, seconds: float) -> float:
    """Find the loudest moment of a 16-bit recording after that time, from 0 to 1."""
    with wave.open(io.BytesIO(recorded)) as file:
        start = min(round(seconds * file.getframerate()), file.getnframes())
        file.setpos(start)
        samples = array.array("h", file.readframes(file.getnframes() - start))
    return max(map(abs, samples), default=0) / _LOUDEST
