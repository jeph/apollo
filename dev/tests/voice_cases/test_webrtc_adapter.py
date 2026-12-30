from __future__ import annotations

import array
import asyncio
import itertools

import aiortc
import av
import pytest

from apollo_dev.voice_cases import speech_adapter, webrtc_adapter

_TONE = array.array("h", ([9_000] * 50 + [-9_000] * 50) * 240).tobytes()


class _Voice:
    def __init__(self) -> None:
        self.peer = aiortc.RTCPeerConnection(aiortc.RTCConfiguration(iceServers=[]))
        self.tracks: asyncio.Queue[aiortc.MediaStreamTrack] = asyncio.Queue()
        self.messages: asyncio.Queue[object] = asyncio.Queue()
        self.peer.on("track", self.tracks.put_nowait)
        self.peer.on("datachannel", self._greet)

    async def answer(self, offer: str) -> str:
        await self.peer.setRemoteDescription(
            aiortc.RTCSessionDescription(sdp=offer, type="offer")
        )
        await self.peer.setLocalDescription(await self.peer.createAnswer())
        return self.peer.localDescription.sdp

    def _greet(self, channel: aiortc.RTCDataChannel) -> None:
        assert channel.label == "oai-events"
        channel.on("message", self.messages.put_nowait)
        channel.send("hello")


class TestAiortcCallClient:
    def test_should_carry_speech_in_real_time_and_messages_both_ways(self) -> None:
        async def talk() -> tuple[object, object, set[int], int]:
            voice = _Voice()
            heard: asyncio.Queue[str] = asyncio.Queue()
            client = webrtc_adapter.AiortcCallClient(voice.answer, {"beep": _TONE})
            try:
                await client.call(heard.put_nowait, lambda: None)
                client.send("hi")
                assert client.play("beep") == pytest.approx(0.5)
                track = await voice.tracks.get()
                frames = [await track.recv() for _ in range(40)]
                greeting = await heard.get()
                message = await voice.messages.get()
            finally:
                await client.close()
                await voice.peer.close()
            steps: set[int] = set()
            loudest = 0
            for before, now in itertools.pairwise(frames):
                assert isinstance(now, av.AudioFrame)
                assert now.pts is not None
                assert before.pts is not None
                steps.add(now.pts - before.pts)
                loudest = max(loudest, *array.array("h", bytes(now.planes[0])))
            return greeting, message, steps, loudest

        greeting, message, steps, loudest = asyncio.run(asyncio.wait_for(talk(), 15))

        assert (greeting, message) == ("hello", "hi")
        assert steps == {speech_adapter.SAMPLE_RATE // 50}
        assert loudest > 4_000
