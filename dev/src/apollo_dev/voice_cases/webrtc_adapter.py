from __future__ import annotations

import array
import asyncio
import fractions
from typing import TYPE_CHECKING, override

import aiortc
import av
from aiortc import mediastreams

from apollo_dev.voice_cases import performance, speech_adapter

if TYPE_CHECKING:
    from collections.abc import Awaitable, Callable, Mapping

_CHANNEL = "oai-events"
_CONNECT_SECONDS = 15
_LOUDEST = 32_768
_FRAME_SAMPLES = int(speech_adapter.SAMPLE_RATE * mediastreams.AUDIO_PTIME)
_SAMPLE = array.array("h")


class AiortcCallClient:
    def __init__(
        self,
        exchange: Callable[[str], Awaitable[str]],
        speech: Mapping[str, bytes],
    ) -> None:
        self._exchange = exchange
        self._speech = speech
        self._peer = aiortc.RTCPeerConnection(aiortc.RTCConfiguration(iceServers=[]))
        self._microphone = _Microphone()
        self._peer.addTrack(self._microphone)
        self._channel = self._peer.createDataChannel(_CHANNEL)
        self._listening: asyncio.Task[None] | None = None
        self._voice_level = 0.0

    @property
    def microphone_level(self) -> float:
        return self._microphone.level

    @property
    def voice_level(self) -> float:
        return self._voice_level

    async def call(
        self, on_message: Callable[[str], None], on_lost: Callable[[], None]
    ) -> None:
        is_open = asyncio.Event()
        self._channel.on("open", is_open.set)
        self._channel.on("message", on_message)
        self._peer.on("track", self._listen)
        await self._peer.setLocalDescription(await self._peer.createOffer())
        answer = await self._exchange(self._peer.localDescription.sdp)
        try:
            async with asyncio.timeout(_CONNECT_SECONDS):
                await self._peer.setRemoteDescription(
                    aiortc.RTCSessionDescription(sdp=answer, type="answer")
                )
                await is_open.wait()
        except TimeoutError as error:
            msg = "the call did not connect"
            raise performance.CallFailedError(msg) from error
        self._channel.on("close", on_lost)

    def play(self, text: str) -> float:
        speech = self._speech[text]
        self._microphone.speech = speech
        return len(speech) / _SAMPLE.itemsize / speech_adapter.SAMPLE_RATE

    def send(self, message: str) -> None:
        if self._channel.readyState == "open":
            self._channel.send(message)

    async def close(self) -> None:
        await self._peer.close()

    def _listen(self, track: mediastreams.MediaStreamTrack) -> None:
        self._listening = asyncio.create_task(self._measure(track))

    async def _measure(self, track: mediastreams.MediaStreamTrack) -> None:
        while True:
            try:
                frame = await track.recv()
            except mediastreams.MediaStreamError:
                return
            if isinstance(frame, av.AudioFrame):
                self._voice_level = _level(bytes(frame.planes[0]))


class _Microphone(aiortc.AudioStreamTrack):
    def __init__(self) -> None:
        super().__init__()
        self.speech = b""
        self.level = 0.0
        self._sent_samples = 0

    @override
    async def recv(self) -> av.AudioFrame:
        await super().recv()
        frame = av.AudioFrame(layout="mono", samples=_FRAME_SAMPLES, format="s16")
        size = _FRAME_SAMPLES * _SAMPLE.itemsize
        sound = self.speech[:size].ljust(size, b"\0")
        self.speech = self.speech[size:]
        self.level = _level(sound)
        frame.planes[0].update(sound)
        frame.sample_rate = speech_adapter.SAMPLE_RATE
        frame.time_base = fractions.Fraction(1, speech_adapter.SAMPLE_RATE)
        frame.pts = self._sent_samples
        self._sent_samples += _FRAME_SAMPLES
        return frame


def _level(sound: bytes) -> float:
    samples = array.array("h", sound)
    return max(map(abs, samples)) / _LOUDEST
