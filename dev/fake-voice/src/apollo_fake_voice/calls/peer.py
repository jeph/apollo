from __future__ import annotations

import array
import asyncio
import dataclasses
import logging
import time
from typing import TYPE_CHECKING, Protocol

import aiortc
import av
from aiortc import mediastreams

from apollo_fake_voice.calls import conversation, desk, sdp, sound

if TYPE_CHECKING:
    from collections.abc import Callable, Coroutine, Mapping

    from apollo_fake_voice.calls import record

_LAST_MESSAGE_SECONDS = 0.25
_LOGGER = logging.getLogger(__name__)


@dataclasses.dataclass(frozen=True)
class MediaSettings:
    advertised_addresses: tuple[sdp.Address, ...] = ()
    tick_seconds: float = conversation.TICK_MS / 1000
    pause_seconds: float = 0.8
    connect_timeout_seconds: float = 30.0


class Listener(Protocol):
    def __call__(
        self, track: aiortc.MediaStreamTrack, /
    ) -> Coroutine[None, None, None]: ...


class Ear:
    def __init__(self, heard: record.HeardAudio, pause_seconds: float) -> None:
        self._heard = heard
        self._pause_seconds = pause_seconds
        self._recorder = av.AudioResampler("s16", "mono", sound.RECORDING_RATE)
        self._last_speech_at = float("-inf")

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
        return conversation.Hearing(
            has_audio=self._heard.seconds > 0,
            is_speaking=time.monotonic() - self._last_speech_at < self._pause_seconds,
        )


class Peer:
    def __init__(
        self, settings: MediaSettings, listeners: Mapping[str, Listener]
    ) -> None:
        self.connection = aiortc.RTCPeerConnection(
            aiortc.RTCConfiguration(iceServers=[])
        )
        self._settings = settings
        self._listeners = listeners
        self._listening: set[asyncio.Task[None]] = set()
        self._channel: asyncio.Future[aiortc.RTCDataChannel] = (
            asyncio.get_running_loop().create_future()
        )
        self.connection.on("track", self._on_track)

    async def take_offer(self, offer: str) -> None:
        try:
            await self.connection.setRemoteDescription(
                aiortc.RTCSessionDescription(
                    sdp=sdp.without_candidates(offer), type="offer"
                )
            )
        except (ValueError, aiortc.InvalidAccessError) as error:
            msg = f"The SDP offer is not valid: {error}"
            raise desk.InvalidOfferError(msg) from error
        usable = {
            transceiver.kind
            for transceiver in self.connection.getTransceivers()
            if transceiver.mid is not None and not transceiver.stopped
        }
        if self.connection.sctp is None or self._listeners.keys() - usable:
            tracks = ", ".join(self._listeners)
            msg = f"The SDP offer needs a data channel and these tracks: {tracks}."
            raise desk.InvalidOfferError(msg)

    async def answer(self) -> str:
        await self.connection.setLocalDescription(await self.connection.createAnswer())
        answer = self.connection.localDescription.sdp
        if not sdp.has_candidates(answer):
            msg = "No free UDP port for this call."
            raise desk.NoMediaPortError(msg)
        return sdp.advertise(
            sdp.without_idle_senders(answer), self._settings.advertised_addresses
        )

    def use_channel(
        self,
        channel: aiortc.RTCDataChannel,
        on_message: Callable[[str | bytes], None],
    ) -> None:
        if self._channel.done():
            _LOGGER.warning("Ignored data channel %r", channel.label)
            return
        channel.on("message", on_message)
        self._channel.set_result(channel)

    async def wait_for_channel(self) -> aiortc.RTCDataChannel | None:
        try:
            async with asyncio.timeout(self._settings.connect_timeout_seconds):
                return await self._channel
        except TimeoutError:
            _LOGGER.warning(
                "A call never connected (ICE: %s, connection: %s)",
                self.connection.iceConnectionState,
                self.connection.connectionState,
            )
            return None

    def has_client_left(self, channel: aiortc.RTCDataChannel) -> bool:
        return channel.readyState != "open" or self.connection.connectionState in {
            "failed",
            "closed",
        }

    async def drop(self, channel: aiortc.RTCDataChannel) -> None:
        """Go silent without a goodbye, as when the network is gone."""
        await channel.transport.transport.transport.stop()

    async def let_last_message_arrive(self) -> None:
        await asyncio.sleep(_LAST_MESSAGE_SECONDS)

    async def close(self) -> None:
        await self.connection.close()
        for listening in self._listening:
            listening.cancel()
        if self._listening:
            await asyncio.wait(self._listening)

    def _on_track(self, track: aiortc.MediaStreamTrack) -> None:
        listen = self._listeners.get(track.kind)
        if listen is not None:
            self._listening.add(asyncio.create_task(listen(track)))
