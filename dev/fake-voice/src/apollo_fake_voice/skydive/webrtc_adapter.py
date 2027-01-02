from __future__ import annotations

import asyncio
import dataclasses
import json
from typing import TYPE_CHECKING

import aiortc
import av
from aiortc import mediastreams
from av.video import reformatter

from apollo_fake_voice import json_fields
from apollo_fake_voice.calls import peer, switchboard
from apollo_fake_voice.skydive import (
    conversation,
    picture_clock,
    pictures,
    scripts,
    skydive_messages,
)

if TYPE_CHECKING:
    from apollo_fake_voice.calls import events, record
    from apollo_fake_voice.skydive import desk

_TICK_SECONDS = 0.02
_VIDEO_CODEC = "video/H264"
_NTP_AHEAD_OF_UNIX_MS = 2_208_988_800_000


class _NeverSpeaks(aiortc.MediaStreamTrack):
    """Skydive offers to send audio, but no packet ever comes."""

    kind = "audio"

    async def recv(self) -> av.AudioFrame:
        await asyncio.Event().wait()
        raise mediastreams.MediaStreamError


@dataclasses.dataclass(frozen=True)
class _Image:
    frame: av.VideoFrame

    def to_png(self) -> bytes:
        encoder = av.CodecContext.create("png", "w")
        picture = reformatter.VideoReformatter().reformat(self.frame, format="rgb24")
        encoder.width, encoder.height = picture.width, picture.height
        encoder.pix_fmt = picture.format.name
        encoder.time_base = picture.time_base
        encoder.thread_count = 1
        return b"".join(
            bytes(packet) for packet in [*encoder.encode(picture), *encoder.encode()]
        )


def _h264() -> list[aiortc.RTCRtpCodecCapability]:
    capabilities = aiortc.RTCRtpReceiver.getCapabilities("video")
    codecs = [] if capabilities is None else capabilities.codecs
    return [codec for codec in codecs if codec.mimeType == _VIDEO_CODEC]


class _SkydiveLine:
    def __init__(
        self,
        session: desk.Session,
        settings: peer.MediaSettings,
        clock: record.Clock,
        ids: events.IdGenerator,
    ) -> None:
        self._session = session
        self._settings = settings
        self._clock = clock
        self._ids = ids
        self._voice = _NeverSpeaks()
        ear = peer.Ear(session.heard, settings.pause_seconds)
        self._peer = peer.Peer(settings, {"audio": ear.listen, "video": self._watch})
        self._receiver = self._receive_video()

    def _receive_video(self) -> picture_clock.DatedReceiver:
        connection = self._peer.connection
        connection.addTransceiver(self._voice)
        video = connection.addTransceiver("video", direction="recvonly")
        video.setCodecPreferences(_h264())
        return picture_clock.dated(video.receiver)

    async def answer(self) -> str:
        await self._peer.take_offer(self._session.offer.sdp)
        channel = self._peer.connection.createDataChannel(
            "", negotiated=True, id=skydive_messages.CHANNEL_ID
        )
        channel.on("open", lambda: self._peer.use_channel(channel, self._on_message))
        return await self._peer.answer()

    async def run(self) -> None:
        channel = await self._peer.wait_for_channel()
        if channel is None:
            self._session.end("never_connected")
            return
        self._session.activate()
        talk = self._session.conversation
        while talk.ending is None:
            if self._peer.has_client_left(channel):
                self._session.end("client_left")
                return
            for event in talk.tick(self._session.seconds()):
                message = skydive_messages.encode(event, self._ids.next_id("event"))
                channel.send(json.dumps(message, ensure_ascii=False))
                self._session.log_sent(message)
            await asyncio.sleep(_TICK_SECONDS)
        match talk.ending:
            case scripts.Drop():
                self._session.end("dropped")
                await self._peer.drop(channel)
            case scripts.End(reason=reason):
                self._session.end(reason)
                await self._peer.let_last_message_arrive()

    async def close(self) -> None:
        self._voice.stop()
        await self._peer.close()

    def end(self, reason: str) -> None:
        self._session.end(reason)

    async def _watch(self, track: aiortc.MediaStreamTrack) -> None:
        while True:
            try:
                frame = await track.recv()
            except mediastreams.MediaStreamError:
                return
            if isinstance(frame, av.VideoFrame) and frame.pts is not None:
                self._see(frame, frame.pts)

    def _see(self, frame: av.VideoFrame, pts: int) -> None:
        size = pictures.Size(frame.width, frame.height)
        if size.is_too_large:
            self._session.conversation.break_off("pictures_too_large")
            return
        self._session.pictures.add(
            pictures.Picture(
                at=self._session.seconds(),
                size=size,
                arrived_ntp_ms=self._clock.now_unix_ms() + _NTP_AHEAD_OF_UNIX_MS,
                taken_ntp_ms=self._receiver.taken_ntp_ms(pts),
            ),
            _Image(frame),
        )

    def _on_message(self, raw: str | bytes) -> None:
        try:
            message = json_fields.parse_object(raw)
        except json_fields.InvalidPayloadError:
            self._session.log_received({"unreadable": repr(raw)})
            self._session.conversation.receive(conversation.Invalid())
            return
        self._session.log_received(message)
        self._session.conversation.receive(skydive_messages.decode(message))


class WebRtcConnector:
    def __init__(
        self,
        settings: peer.MediaSettings,
        clock: record.Clock,
        ids: events.IdGenerator,
    ) -> None:
        self._settings = settings
        self._clock = clock
        self._ids = ids
        self._switchboard = switchboard.Switchboard()

    async def connect(self, session: desk.Session) -> str:
        return await self._switchboard.connect(
            _SkydiveLine(session, self._settings, self._clock, self._ids)
        )

    async def hang_up_all(self, reason: str) -> None:
        await self._switchboard.hang_up_all(reason)
