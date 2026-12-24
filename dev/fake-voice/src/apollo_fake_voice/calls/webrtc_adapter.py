from __future__ import annotations

import array
import asyncio
import dataclasses
import fractions
import json
import logging
import time
from typing import TYPE_CHECKING

import aiortc
import av
from aiortc import mediastreams

from apollo_fake_voice import json_fields
from apollo_fake_voice.calls import (
    conversation,
    desk,
    events,
    openai_messages,
    sdp,
    sound,
)

if TYPE_CHECKING:
    from collections.abc import Sequence

CHANNEL = "oai-events"

_LAST_MESSAGE_SECONDS = 0.25
_LOGGER = logging.getLogger(__name__)


@dataclasses.dataclass(frozen=True)
class MediaSettings:
    advertised_addresses: tuple[sdp.Address, ...] = ()
    tick_seconds: float = conversation.TICK_MS / 1000
    pause_seconds: float = 0.8
    connect_timeout_seconds: float = 30.0


class _VoiceTrack(aiortc.MediaStreamTrack):
    kind = "audio"

    def __init__(self, frames: Sequence[bytes]) -> None:
        super().__init__()
        self.is_talking = False
        self._frames = frames
        self._silence = sound.silence()
        self._count = 0
        self._started_at = 0.0

    async def recv(self) -> av.AudioFrame:
        if self._count == 0:
            self._started_at = time.monotonic()
        due = self._started_at + self._count * sound.FRAME_SECONDS
        await asyncio.sleep(due - time.monotonic())
        if self.readyState != "live":
            raise mediastreams.MediaStreamError
        frame = av.AudioFrame(format="s16", layout="mono", samples=sound.FRAME_SAMPLES)
        spoken = self._frames[self._count % len(self._frames)]
        frame.planes[0].update(spoken if self.is_talking else self._silence)
        frame.sample_rate = sound.SAMPLE_RATE
        frame.time_base = fractions.Fraction(1, sound.SAMPLE_RATE)
        frame.pts = self._count * sound.FRAME_SAMPLES
        self._count += 1
        return frame


class _Ear:
    def __init__(self, heard: desk.HeardAudio, pause_seconds: float) -> None:
        self._heard = heard
        self._pause_seconds = pause_seconds
        self._recorder = av.AudioResampler("s16", "mono", sound.RECORDING_RATE)
        self._last_speech_at: float | None = None

    async def listen(self, track: aiortc.MediaStreamTrack) -> None:
        while True:
            try:
                frame = await track.recv()
            except mediastreams.MediaStreamError:
                return
            if isinstance(frame, av.AudioFrame):
                self._hear(frame)

    def _hear(self, frame: av.AudioFrame) -> None:
        size = frame.samples * len(frame.layout.channels) * array.array("h").itemsize
        level = sound.level(memoryview(frame.planes[0])[:size].cast("h"))
        seconds = frame.samples / frame.sample_rate
        self._heard.seconds += seconds
        self._heard.loudest_level = max(self._heard.loudest_level, level)
        if level >= sound.SPEECH_LEVEL:
            self._heard.speech_seconds += seconds
            self._last_speech_at = time.monotonic()
        for part in self._recorder.resample(frame):
            size = part.samples * array.array("h").itemsize
            self._heard.recording += memoryview(part.planes[0])[:size]

    def hearing(self) -> conversation.Hearing:
        last = self._last_speech_at
        return conversation.Hearing(
            has_audio=self._heard.seconds > 0,
            is_speaking=last is not None
            and time.monotonic() - last < self._pause_seconds,
        )


class _LiveCall:
    def __init__(
        self,
        call: desk.Call,
        settings: MediaSettings,
        voice_frames: Sequence[bytes],
    ) -> None:
        self._call = call
        self._settings = settings
        self._peer = aiortc.RTCPeerConnection(aiortc.RTCConfiguration(iceServers=[]))
        self._voice = _VoiceTrack(voice_frames)
        self._ear = _Ear(call.heard, settings.pause_seconds)
        self._listening: asyncio.Task[None] | None = None
        self._channel: asyncio.Future[aiortc.RTCDataChannel] = (
            asyncio.get_running_loop().create_future()
        )
        self._peer.on("track", self._on_track)
        self._peer.on("datachannel", self._on_channel)

    async def answer(self) -> str:
        offer = sdp.without_candidates(self._call.offer.sdp)
        try:
            await self._peer.setRemoteDescription(
                aiortc.RTCSessionDescription(sdp=offer, type="offer")
            )
        except (ValueError, aiortc.InvalidAccessError) as error:
            msg = f"The SDP offer is not valid: {error}"
            raise desk.InvalidOfferError(msg) from error
        kinds = [transceiver.kind for transceiver in self._peer.getTransceivers()]
        if "audio" not in kinds or self._peer.sctp is None:
            msg = "The SDP offer needs an audio track and a data channel."
            raise desk.InvalidOfferError(msg)
        self._peer.addTrack(self._voice)
        await self._peer.setLocalDescription(await self._peer.createAnswer())
        answer = self._peer.localDescription.sdp
        if not sdp.has_candidates(answer):
            msg = "No free UDP port for this call."
            raise desk.NoMediaPortError(msg)
        return sdp.advertise(answer, self._settings.advertised_addresses)

    async def run(self) -> None:
        try:
            async with asyncio.timeout(self._settings.connect_timeout_seconds):
                channel = await self._channel
        except TimeoutError:
            _LOGGER.warning(
                "A call never connected (ICE: %s, connection: %s)",
                self._peer.iceConnectionState,
                self._peer.connectionState,
            )
            self._call.end("never_connected")
            return
        self._call.activate()
        await self._converse(channel)

    async def close(self) -> None:
        self._voice.stop()
        await self._peer.close()
        if self._listening is not None:
            self._listening.cancel()
            await asyncio.wait([self._listening])

    def _on_track(self, track: aiortc.MediaStreamTrack) -> None:
        if track.kind == "audio":
            self._listening = asyncio.create_task(self._ear.listen(track))

    def _on_channel(self, channel: aiortc.RTCDataChannel) -> None:
        if channel.label != CHANNEL or self._channel.done():
            _LOGGER.warning("Ignored data channel %r", channel.label)
            return
        channel.on("message", self._on_message)
        self._channel.set_result(channel)

    def _on_message(self, raw: str | bytes) -> None:
        try:
            message = json_fields.parse_object(raw)
        except json_fields.InvalidPayloadError as error:
            self._call.log_received({"unreadable": repr(raw)})
            self._call.conversation.receive(events.Invalid(str(error), "type"))
            return
        self._call.log_received(message)
        self._call.conversation.receive(openai_messages.decode(message))

    async def _converse(self, channel: aiortc.RTCDataChannel) -> None:
        talk = self._call.conversation
        loop = asyncio.get_running_loop()
        next_tick_at = loop.time()
        while talk.ending is None:
            if self._has_client_left(channel):
                self._call.end("client_left")
                return
            for event in talk.tick(self._ear.hearing()):
                message = openai_messages.encode(event)
                channel.send(json.dumps(message, ensure_ascii=False))
                self._call.log_sent(message)
            self._voice.is_talking = talk.is_talking
            next_tick_at += self._settings.tick_seconds
            await asyncio.sleep(next_tick_at - loop.time())
        self._call.end(talk.ending.reason)
        if talk.ending.how == "dropped":
            await self._vanish()
            return
        await asyncio.sleep(_LAST_MESSAGE_SECONDS)

    def _has_client_left(self, channel: aiortc.RTCDataChannel) -> bool:
        return channel.readyState != "open" or self._peer.connectionState in {
            "failed",
            "closed",
        }

    async def _vanish(self) -> None:
        if self._peer.sctp is not None:
            await self._peer.sctp.transport.transport.stop()


class WebRtcConnector:
    def __init__(self, settings: MediaSettings) -> None:
        self._settings = settings
        self._voice_frames = sound.voice_frames()
        self._talking: dict[asyncio.Task[None], desk.Call] = {}
        self._closing: set[asyncio.Task[None]] = set()
        self._times_hung_up = 0

    async def connect(self, call: desk.Call) -> str:
        times_hung_up = self._times_hung_up
        live = _LiveCall(call, self._settings, self._voice_frames)
        try:
            answer = await live.answer()
        except BaseException:
            await live.close()
            raise
        if self._times_hung_up != times_hung_up:
            await live.close()
            msg = "The fake voice hung up while this call was starting."
            raise desk.HungUpWhileStartingError(msg)
        talking = asyncio.create_task(live.run())
        self._talking[talking] = call
        talking.add_done_callback(self._talking.pop)
        closing = asyncio.create_task(_close_after(talking, live))
        self._closing.add(closing)
        closing.add_done_callback(self._closing.discard)
        return answer

    async def hang_up_all(self, reason: str) -> None:
        self._times_hung_up += 1
        for talking, call in self._talking.items():
            call.end(reason)
            talking.cancel()
        if self._closing:
            await asyncio.wait(self._closing)


async def _close_after(talking: asyncio.Task[None], live: _LiveCall) -> None:
    await asyncio.wait([talking])
    await live.close()
