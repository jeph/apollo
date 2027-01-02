from __future__ import annotations

import asyncio
import contextlib
import json
from typing import TYPE_CHECKING

import aiortc
import av

from apollo_fake_voice.skydive import http_adapter
from tests.calls import call_client

if TYPE_CHECKING:
    from collections.abc import AsyncGenerator, Callable

    import aiohttp

    from apollo_fake_voice.calls import peer

type Message = dict[str, object]

WIDTH, HEIGHT = 698, 1568
H264 = "video/H264"
COMPUTER: Message = {
    "platform": "windows",
    "reasoning_effort": "low",
    "timing": {
        "sleep_mode": "relative",
        "client_monotonic": True,
        "client_action_freshness": True,
    },
    "keyboard": {"keys": ["ctrl", "enter", "win"], "symbolic_hotkeys": []},
    "drawing": {"supported": ["ink"]},
    "previews": [],
    "command_extensions": ["confirm", "hangup"],
}
SESSION: Message = {
    "type": "skydive",
    "context": f"Screen: {WIDTH}x{HEIGHT}. Coordinates are pixels in the image.\n",
    "computer": COMPUTER,
    "tools": [
        {
            "type": "function",
            "name": "read_screen",
            "description": "Read the screen.",
            "parameters": {"type": "object", "properties": {}, "required": []},
        }
    ],
}

_PATIENCE_SECONDS = 15


class _Screen(aiortc.VideoStreamTrack):
    def __init__(self, width: int, height: int) -> None:
        super().__init__()
        self._picture = av.VideoFrame(width, height, "yuv420p")
        for plane, shade in zip(self._picture.planes, (180, 90, 200), strict=True):
            plane.update(bytes([shade]) * plane.buffer_size)

    async def recv(self) -> av.VideoFrame:
        self._picture.pts, self._picture.time_base = await self.next_timestamp()
        return self._picture


class PilotClient:
    def __init__(
        self,
        http: aiohttp.ClientSession,
        *,
        width: int = WIDTH,
        height: int = HEIGHT,
        codec: str = H264,
    ) -> None:
        self.http = http
        self.id = ""
        self.answer = ""
        self.events: list[Message] = []
        self.peer = aiortc.RTCPeerConnection(aiortc.RTCConfiguration(iceServers=[]))
        self.microphone = call_client.Microphone()
        self.peer.addTrack(self.microphone)
        video = self.peer.addTransceiver(_Screen(width, height), direction="sendonly")
        capabilities = aiortc.RTCRtpSender.getCapabilities("video")
        assert capabilities is not None
        video.setCodecPreferences(
            [known for known in capabilities.codecs if known.mimeType == codec]
        )
        self.channel = self.peer.createDataChannel("", negotiated=True, id=0)
        self.channel.on("message", lambda raw: self.events.append(json.loads(raw)))

    async def dial(self, session: Message | None = None) -> aiohttp.ClientResponse:
        await self.peer.setLocalDescription(await self.peer.createOffer())
        return await self.post(offer(self.peer.localDescription.sdp, session))

    async def post(self, body: Message) -> aiohttp.ClientResponse:
        return await self.http.post(http_adapter.SESSIONS_PATH, json=body)

    async def start(self, session: Message | None = None) -> None:
        await self.connect(session)
        await until(lambda: self.events != [])

    async def connect(self, session: Message | None = None) -> None:
        async with await self.dial(session) as response:
            body = await response.json()
            assert response.status == 201, body
        self.id = str(call_client.field(body, "session", "id"))
        self.answer = str(call_client.field(body, "transport", "sdp"))
        await self.peer.setRemoteDescription(
            aiortc.RTCSessionDescription(sdp=self.answer, type="answer")
        )

    async def queue(self, *steps: Message) -> aiohttp.ClientResponse:
        return await self.http.post(
            "/_control/skydive/queue", json={"scripts": [{"steps": list(steps)}]}
        )

    def send(self, kind: str, event_id: str, **fields: object) -> None:
        event = {"type": kind, "event_id": event_id, **fields}
        self.channel.send(json.dumps(event))

    def answer_commands(self, event_id: str, **results: Message) -> None:
        self.send(
            "computer.command.results",
            event_id,
            results=[
                {"command_id": command_id, "timestamp": 1.0, **result}
                for command_id, result in results.items()
            ],
            held_modifiers=[],
        )

    async def wait_for(self, kind: str, count: int = 1) -> list[Message]:
        await until(lambda: len(self.of_kind(kind)) >= count)
        return self.of_kind(kind)

    def of_kind(self, kind: str) -> list[Message]:
        return [event for event in self.events if event["type"] == kind]

    async def inspect(self) -> Message:
        async with self.http.get("/_control/skydive/sessions") as response:
            body = await response.json()
        sessions = call_client.field(body, "sessions")
        assert isinstance(sessions, list)
        [session] = [session for session in sessions if session["id"] == self.id]
        return {str(name): value for name, value in session.items()}

    async def wait_for_pictures(self, count: int) -> Message:
        async with asyncio.timeout(_PATIENCE_SECONDS):
            while True:
                session = await self.inspect()
                if call_client.number(session, "pictures", "count") >= count:
                    return session
                await asyncio.sleep(0.05)

    async def wait_for_end(self) -> object:
        async with asyncio.timeout(_PATIENCE_SECONDS):
            while True:
                session = await self.inspect()
                if session["state"] == "ended":
                    return session["ended_by"]
                await asyncio.sleep(0.05)

    async def get(self, what: str) -> aiohttp.ClientResponse:
        return await self.http.get(f"/_control/skydive/sessions/{self.id}/{what}")


def offer(sdp: str, session: Message | None = None) -> Message:
    transport: Message = {"type": "webrtc", "dcid": 0, "sdp": sdp}
    return {"session": session or SESSION, "transport": transport}


async def until(is_true: Callable[[], bool]) -> None:
    async with asyncio.timeout(_PATIENCE_SECONDS):
        while True:
            if is_true():
                return
            await asyncio.sleep(0.02)


@contextlib.asynccontextmanager
async def client_at_fake(
    *,
    width: int = WIDTH,
    height: int = HEIGHT,
    codec: str = H264,
    settings: peer.MediaSettings = call_client.FAST,
) -> AsyncGenerator[PilotClient]:
    async with call_client.running_fake(settings) as http:
        client = PilotClient(http, width=width, height=height, codec=codec)
        try:
            yield client
        finally:
            await client.peer.close()
