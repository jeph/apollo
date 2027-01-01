from __future__ import annotations

import asyncio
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
    desk,
    events,
    openai_messages,
    peer,
    sound,
    switchboard,
)

if TYPE_CHECKING:
    from collections.abc import Sequence

CHANNEL = "oai-events"

_LAST_MESSAGE_SECONDS = 0.25
_LOGGER = logging.getLogger(__name__)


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


class _LiveCall:
    def __init__(
        self,
        call: desk.Call,
        settings: peer.MediaSettings,
        voice_frames: Sequence[bytes],
    ) -> None:
        self._call = call
        self._settings = settings
        self._voice = _VoiceTrack(voice_frames)
        self._ear = peer.Ear(call.heard, settings.pause_seconds)
        self._peer = peer.Peer(settings, {"audio": self._ear.listen})
        self._peer.connection.on("datachannel", self._on_channel)

    async def answer(self) -> str:
        await self._peer.take_offer(self._call.offer.sdp)
        self._peer.connection.addTrack(self._voice)
        return await self._peer.answer()

    async def run(self) -> None:
        channel = await self._peer.wait_for_channel()
        if channel is None:
            self._call.end("never_connected")
            return
        self._call.activate()
        await self._converse(channel)

    async def close(self) -> None:
        self._voice.stop()
        await self._peer.close()

    def end(self, reason: str) -> None:
        self._call.end(reason)

    def _on_channel(self, channel: aiortc.RTCDataChannel) -> None:
        if channel.label != CHANNEL:
            _LOGGER.warning("Ignored data channel %r", channel.label)
            return
        self._peer.use_channel(channel, self._on_message)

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
            if self._peer.has_client_left(channel):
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
            await channel.transport.transport.transport.stop()
            return
        await asyncio.sleep(_LAST_MESSAGE_SECONDS)


class WebRtcConnector:
    def __init__(self, settings: peer.MediaSettings) -> None:
        self._settings = settings
        self._voice_frames = sound.voice_frames()
        self._switchboard = switchboard.Switchboard()

    async def connect(self, call: desk.Call) -> str:
        return await self._switchboard.connect(
            _LiveCall(call, self._settings, self._voice_frames)
        )

    async def hang_up_all(self, reason: str) -> None:
        await self._switchboard.hang_up_all(reason)
