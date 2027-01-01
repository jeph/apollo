from __future__ import annotations

import array
import asyncio
import contextlib
import json
from typing import TYPE_CHECKING

import aiohttp
import aiortc
import av
from aiohttp import web
from aiortc import mediastreams

from apollo_fake_voice import main
from apollo_fake_voice.calls import desk, http_adapter, peer, sound, webrtc_adapter
from apollo_fake_voice.checks import desk as checks_desk
from apollo_fake_voice.skydive import desk as skydive_desk
from apollo_fake_voice.skydive import webrtc_adapter as skydive_webrtc_adapter

if TYPE_CHECKING:
    from collections.abc import AsyncGenerator, Callable

type Message = dict[str, object]

SESSION: Message = {
    "model": "gpt-live-1.2-codex",
    "instructions": "You are Apollo.",
    "audio": {"output": {"voice": "juniper"}},
    "delegation": {"type": "client"},
}
START_QUERY = {"intent": "quicksilver", "architecture": "avas"}
FAST = peer.MediaSettings(tick_seconds=0.02, pause_seconds=0.1)

_PATIENCE_SECONDS = 10
_TONE = array.array("h", ([8_000] * 8 + [-8_000] * 8) * 10).tobytes()


class Microphone(aiortc.AudioStreamTrack):
    def __init__(self) -> None:
        super().__init__()
        self.is_speaking = False

    async def recv(self) -> av.AudioFrame:
        frame = await super().recv()
        assert isinstance(frame, av.AudioFrame)
        if self.is_speaking:
            frame.planes[0].update(_TONE)
        return frame


class CallClient:
    def __init__(self, http: aiohttp.ClientSession) -> None:
        self.http = http
        self.events: list[Message] = []
        self.loudest = 0.0
        self.audio_seconds = 0.0
        self.peer = aiortc.RTCPeerConnection(aiortc.RTCConfiguration(iceServers=[]))
        self.microphone = Microphone()
        self.peer.addTrack(self.microphone)
        self.channel = self.peer.createDataChannel(webrtc_adapter.CHANNEL)
        self.channel.on("message", self._receive)
        self.peer.on("track", self._listen)
        self.hung_up = asyncio.Event()
        self.channel.on("close", self.hung_up.set)
        self._news = asyncio.Condition()
        self._tasks: set[asyncio.Task[None]] = set()

    async def queue(self, *scripts: Message) -> None:
        async with self.http.post(
            "/_control/queue", json={"scripts": list(scripts)}
        ) as response:
            assert response.status == 200, await response.text()

    async def dial(self) -> aiohttp.ClientResponse:
        await self.peer.setLocalDescription(await self.peer.createOffer())
        return await self.http.post(
            http_adapter.CALLS_PATH,
            params=START_QUERY,
            json={"sdp": self.peer.localDescription.sdp, "session": SESSION},
        )

    async def call(self, connect_delay_seconds: float = 0) -> None:
        async with await self.dial() as response:
            answer = await response.text()
            assert response.status == 201, answer
        await asyncio.sleep(connect_delay_seconds)
        await self.peer.setRemoteDescription(
            aiortc.RTCSessionDescription(sdp=answer, type="answer")
        )
        await self.wait_for("session.started")

    async def speak(self, seconds: float = 0.2) -> None:
        self.microphone.is_speaking = True
        await asyncio.sleep(seconds)
        self.microphone.is_speaking = False

    def send(self, message: Message) -> None:
        self.channel.send(json.dumps(message))

    def append(
        self,
        delegation_id: object,
        text: str,
        channel: str = "speakable",
    ) -> None:
        self.send(
            {
                "type": "delegation.context.append",
                "delegation_item_id": delegation_id,
                "channel": channel,
                "content": [{"type": "input_text", "text": text}],
            }
        )

    async def wait_until(self, is_true: Callable[[], bool]) -> None:
        async with asyncio.timeout(_PATIENCE_SECONDS), self._news:
            await self._news.wait_for(is_true)

    async def wait_for(self, kind: str, count: int = 1) -> list[Message]:
        await self.wait_until(lambda: len(self.of_kind(kind)) >= count)
        return self.of_kind(kind)

    async def wait_for_turns(self, role: str, count: int) -> list[str]:
        await self.wait_until(lambda: len(self.said_by(role)) >= count)
        return self.said_by(role)

    async def hand_off(self) -> object:
        [created, *_] = await self.wait_for("delegation.created")
        return field(created, "item", "id")

    def of_kind(self, kind: str) -> list[Message]:
        return [event for event in self.events if event["type"] == kind]

    def said_by(self, role: str) -> list[str]:
        return [
            str(field(event, "turn", "transcript"))
            for event in self.of_kind("turn.done")
            if field(event, "turn", "role") == role
        ]

    def heard(self) -> str:
        return "".join(
            str(field(event, "item", "text"))
            for event in self.of_kind("input_transcript.added")
        )

    async def inspect(self) -> Message:
        async with self.http.get("/_control/calls") as response:
            call = field(await response.json(), "calls", 0)
            assert isinstance(call, dict)
            return {str(name): value for name, value in call.items()}

    async def close(self) -> None:
        await self.peer.close()
        for task in self._tasks:
            task.cancel()

    def _receive(self, raw: str) -> None:
        self.events.append(json.loads(raw))
        self._spawn_news()

    def _spawn_news(self) -> None:
        task = asyncio.create_task(self._announce())
        self._tasks.add(task)
        task.add_done_callback(self._tasks.discard)

    async def _announce(self) -> None:
        async with self._news:
            self._news.notify_all()

    def _listen(self, track: aiortc.MediaStreamTrack) -> None:
        self._tasks.add(asyncio.create_task(self._measure(track)))

    async def _measure(self, track: aiortc.MediaStreamTrack) -> None:
        with contextlib.suppress(mediastreams.MediaStreamError):
            while True:
                frame = await track.recv()
                assert isinstance(frame, av.AudioFrame)
                self.audio_seconds += frame.samples / frame.sample_rate
                size = frame.samples * len(frame.layout.channels) * 2
                samples = memoryview(frame.planes[0])[:size].cast("h")
                self.loudest = max(self.loudest, sound.level(samples))


def field(message: object, *path: str | int) -> object:
    for name in path:
        if isinstance(name, int):
            assert isinstance(message, list)
            message = message[name]
        else:
            assert isinstance(message, dict)
            message = message[name]
    return message


def number(message: object, *path: str | int) -> float:
    value = field(message, *path)
    assert isinstance(value, int | float)
    return value


@contextlib.asynccontextmanager
async def running_fake(
    settings: peer.MediaSettings = FAST,
) -> AsyncGenerator[aiohttp.ClientSession]:
    clock, ids = main.SystemClock(), main.RandomIdGenerator()
    connector = webrtc_adapter.WebRtcConnector(settings)
    voice_desk = desk.VoiceDesk(connector, clock, ids)
    check_desk = checks_desk.CheckDesk(voice_desk.usage, asyncio.sleep)
    pilot_connector = skydive_webrtc_adapter.WebRtcConnector(settings, clock, ids)
    pilot_desk = skydive_desk.SkydiveDesk(pilot_connector, clock, ids, voice_desk.usage)
    runner = web.AppRunner(http_adapter.create_app(voice_desk, check_desk, pilot_desk))
    await runner.setup()
    site = web.TCPSite(runner, "127.0.0.1", 0)
    await site.start()
    port = runner.addresses[0][1]
    try:
        async with aiohttp.ClientSession(f"http://127.0.0.1:{port}") as http:
            yield http
    finally:
        await connector.hang_up_all("test_over")
        await pilot_connector.hang_up_all("test_over")
        await runner.cleanup()


@contextlib.asynccontextmanager
async def client_at_fake(
    settings: peer.MediaSettings = FAST,
) -> AsyncGenerator[CallClient]:
    async with running_fake(settings) as http:
        client = CallClient(http)
        try:
            yield client
        finally:
            await client.close()
