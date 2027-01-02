from __future__ import annotations

import array
import io
import wave

import pytest

from apollo_dev.live_scenes import recording

_RATE = 1_000


def _record(*seconds: int) -> bytes:
    """Make a recording in which each second has one level."""
    file = io.BytesIO()
    with wave.open(file, "wb") as writer:
        writer.setparams((1, 2, _RATE, 0, "NONE", ""))
        for level in seconds:
            writer.writeframes(array.array("h", [level, -level] * (_RATE // 2)))
    return file.getvalue()


def test_should_leave_out_what_was_recorded_before() -> None:
    recorded = _record(16_384, 0, 3_277)

    assert recording.loudest_since(recorded, 0) == pytest.approx(0.5)
    assert recording.loudest_since(recorded, 1) == pytest.approx(0.1, abs=0.001)


def test_should_hear_nothing_after_the_end_of_the_recording() -> None:
    assert recording.loudest_since(_record(16_384), 5) == 0
