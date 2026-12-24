from __future__ import annotations

import array
import io
import math
import wave

SAMPLE_RATE = 48_000
FRAME_SECONDS = 0.02
FRAME_SAMPLES = 960
SPEECH_LEVEL = 0.01
RECORDING_RATE = 16_000

_FULL_SCALE = 32_768
_PITCH_HERTZ = 150
_SYLLABLES_PER_SECOND = 4
_HARMONICS = (0.4, 0.25, 0.17, 0.11, 0.07)
_PEAK = 0.4


def silence() -> bytes:
    return bytes(FRAME_SAMPLES * array.array("h").itemsize)


def voice_frames() -> tuple[bytes, ...]:
    samples = array.array("h", (_voice_sample(i) for i in range(SAMPLE_RATE)))
    return tuple(
        samples[start : start + FRAME_SAMPLES].tobytes()
        for start in range(0, SAMPLE_RATE, FRAME_SAMPLES)
    )


def _voice_sample(index: int) -> int:
    angle = 2 * math.pi * index / SAMPLE_RATE
    tone = sum(
        weight * math.sin(angle * _PITCH_HERTZ * (number + 1))
        for number, weight in enumerate(_HARMONICS)
    )
    syllable = 0.65 - 0.35 * math.cos(angle * _SYLLABLES_PER_SECOND)
    return round(_FULL_SCALE * _PEAK * syllable * tone)


def level(samples: memoryview) -> float:
    if not samples:
        return 0.0
    return math.sqrt(math.sumprod(samples, samples) / len(samples)) / _FULL_SCALE


def to_wav(recording: bytes) -> bytes:
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(array.array("h").itemsize)
        wav.setframerate(RECORDING_RATE)
        wav.writeframes(recording)
    return buffer.getvalue()
