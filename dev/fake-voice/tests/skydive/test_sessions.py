from __future__ import annotations

import asyncio
import io
import json
import threading
import wave

import av
import pytest

from apollo_fake_voice.calls import peer
from tests.calls import call_client
from tests.skydive import pilot_client

TYPED: pilot_client.Message = {
    "type": "input.text.append",
    "event_id": "mine-1",
    "text": "Olá 👋🏽",
    "source": "typed",
    "submission_id": "typed-1",
}


def media_threads() -> list[str]:
    return [
        thread.name
        for thread in threading.enumerate()
        if thread.name.endswith("-decoder")
    ]


class TestTheStart:
    async def test_should_say_what_it_took_from_the_offer(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.start()
            [created] = client.events

        assert created["type"] == "session.created"
        session = call_client.field(created, "session")
        assert isinstance(session, dict)
        assert session["id"] == client.id
        assert session["tools"] == ["read_screen"]
        assert session["computer"]["platform"] == "windows"
        assert session["computer"]["keyboard"]["layout"] == "en-US"
        assert session["computer"]["timing"] == {"sleep_mode": "relative"}

    @pytest.mark.parametrize(
        ("platform", "own_key", "hotkeys"),
        [("macos", "cmd", ["spotlight", "space_left"]), ("windows", "win", [])],
    )
    async def test_should_add_only_keys_it_knows_to_those_of_the_platform(
        self, platform: str, own_key: str, hotkeys: list[str]
    ) -> None:
        async with pilot_client.client_at_fake() as client:
            session = {
                **pilot_client.SESSION,
                "computer": {
                    **pilot_client.COMPUTER,
                    "platform": platform,
                    "keyboard": {
                        "keys": ["f5", "volume_up"],
                        "symbolic_hotkeys": ["launchpad", "space_left"],
                    },
                    "drawing": {"supported": ["annotations.clear", "paint"]},
                },
            }
            await client.start(session)
            [created] = client.events

        computer = call_client.field(created, "session", "computer")
        assert isinstance(computer, dict)
        keys = computer["keyboard"]["keys"]
        assert own_key in keys
        assert "f5" in keys
        assert "volume_up" not in keys
        assert computer["keyboard"]["symbolic_hotkeys"] == hotkeys
        assert computer["drawing"]["supported"] == ["annotations.clear"]

    async def test_should_not_announce_a_video_of_its_own(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.start()

        video = client.answer.partition("m=video")[2].partition("m=")[0]
        assert "a=recvonly" in video
        assert "a=ssrc" not in video


class TestPictures:
    async def test_should_count_them_with_their_size_and_times(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.start()
            session = await client.wait_for_pictures(60)
            async with await client.get("pictures") as response:
                seen = (await response.json())["pictures"]

        promised = {"width": pilot_client.WIDTH, "height": pilot_client.HEIGHT}
        assert call_client.field(session, "pictures", "promised") == promised
        assert call_client.number(session, "pictures", "wrong_size") == 0
        # aiortc, which sends here, dates its reports by when it got to them. So on a
        # busy computer, its pictures can seem to jump a little.
        ages = [
            picture["arrived_ntp_ms"] - picture["taken_ntp_ms"]
            for picture in seen
            if picture["taken_ntp_ms"] is not None
        ]
        assert len(ages) > 10
        assert max(map(abs, ages)) < 30_000

    async def test_should_notice_another_size_than_promised(self) -> None:
        async with pilot_client.client_at_fake(width=640, height=480) as client:
            await client.start()
            session = await client.wait_for_pictures(3)

        count = call_client.number(session, "pictures", "count")
        latest = call_client.field(session, "pictures", "latest")
        assert call_client.number(session, "pictures", "wrong_size") == count
        assert isinstance(latest, dict)
        assert (latest["width"], latest["height"]) == (640, 480)

    async def test_should_show_the_latest_one(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.start()
            async with await client.get("pictures/latest.png") as too_early:
                pass
            await client.wait_for_pictures(1)
            async with await client.get("pictures/latest.png") as response:
                png = await response.read()

        with av.open(io.BytesIO(png), "r") as picture:
            [frame] = picture.decode(video=0)
        assert too_early.status in {200, 404}
        assert response.content_type == "image/png"
        assert (frame.width, frame.height) == (pilot_client.WIDTH, pilot_client.HEIGHT)


class TestSound:
    async def test_should_hear_the_microphone_and_never_send_a_sound(self) -> None:
        async with pilot_client.client_at_fake() as client:
            heard: list[object] = []

            @client.peer.on("track")
            def listen(track: object) -> None:
                heard.append(track)

            await client.start()
            client.microphone.is_speaking = True
            await asyncio.sleep(1)
            session = await client.inspect()
            stats = await client.peer.getStats()
            async with await client.get("audio") as response:
                recording = await response.read()

        with wave.open(io.BytesIO(recording)) as wav:
            seconds = wav.getnframes() / wav.getframerate()
        audio = client.answer.partition("m=audio")[2].partition("m=")[0]
        received = [stat for stat in stats.values() if stat.type == "inbound-rtp"]
        assert "a=sendrecv" in audio
        assert len(heard) == 1
        assert received == []
        assert call_client.number(session, "audio", "speech_seconds") > 0.3
        assert seconds > 0.3


class TestMessages:
    async def test_should_accept_what_the_user_types_and_keep_it(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.start()
            client.channel.send(json.dumps(TYPED))
            client.channel.send(json.dumps({"type": "audio_clear"}))
            await pilot_client.until(lambda: len(client.events) == 2)
            await pilot_client.until(lambda: client.channel.bufferedAmount == 0)
            await asyncio.sleep(0.2)
            session = await client.inspect()

        accepted = client.events[1]
        received = call_client.field(session, "received")
        assert isinstance(received, list)
        assert accepted == {
            "event_id": accepted["event_id"],
            "type": "input.accepted",
            "client_event_id": "mine-1",
            "delivery": "inference_transport",
        }
        assert [entry["message"] for entry in received] == [
            TYPED,
            {"type": "audio_clear"},
        ]

    async def test_should_reject_events_that_skydive_does_not_take(self) -> None:
        nameless = {key: TYPED[key] for key in TYPED if key != "event_id"}
        nack = {**TYPED, "type": "computer.input.nack", "event_id": "mine-2"}
        too_long = {**TYPED, "text": "é" * 4_097, "event_id": "mine-3"}
        async with pilot_client.client_at_fake() as client:
            await client.start()
            for raw in (
                "no JSON",
                json.dumps(nameless),
                json.dumps(nack),
                json.dumps(too_long),
            ):
                client.channel.send(raw)
            await pilot_client.until(lambda: len(client.events) == 5)
            session = await client.inspect()

        errors = [call_client.field(event, "error") for event in client.events[1:]]
        assert errors == [
            {
                "type": "invalid_request_error",
                "code": "invalid_event",
                "message": "Expected a valid computer-profile event.",
                "param": None,
                **cause,
            }
            for cause in (
                {},
                {},
                {"client_event_id": "mine-2"},
                {"client_event_id": "mine-3"},
            )
        ]
        assert session["state"] == "active"


class TestTheEnd:
    async def test_should_close_without_a_word_if_the_pictures_are_too_large(
        self,
    ) -> None:
        async with pilot_client.client_at_fake(width=2752, height=1548) as client:
            await client.queue({"do": "wait_for_cue"})
            await client.connect()
            await pilot_client.until(lambda: client.channel.readyState == "closed")
            ended_by = await client.wait_for_end()

        assert ended_by == "pictures_too_large"
        assert client.of_kind("session.closed") == []

    async def test_should_notice_that_the_client_left(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.start()
            await client.wait_for_pictures(1)
            await client.peer.close()
            ended_by = await client.wait_for_end()
            await pilot_client.until(lambda: media_threads() == [])

        assert ended_by == "client_left"

    async def test_should_give_up_on_a_client_that_never_connects(self) -> None:
        settings = peer.MediaSettings(connect_timeout_seconds=0.1)
        async with pilot_client.client_at_fake(settings=settings) as client:
            async with await client.dial() as response:
                client.id = (await response.json())["session"]["id"]
            ended_by = await client.wait_for_end()
            await pilot_client.until(lambda: media_threads() == [])

        assert ended_by == "never_connected"

    async def test_should_keep_a_second_session_when_the_first_ends(self) -> None:
        async with pilot_client.client_at_fake() as first:
            second = pilot_client.PilotClient(first.http, width=640, height=480)
            await first.start()
            await second.start()
            await first.wait_for_pictures(1)
            await first.peer.close()
            ended_by = await first.wait_for_end()
            before = await second.wait_for_pictures(1)
            count = call_client.number(before, "pictures", "count")
            after = await second.wait_for_pictures(int(count) + 5)
            await second.peer.close()
            await second.wait_for_end()
            await pilot_client.until(lambda: media_threads() == [])

        assert ended_by == "client_left"
        assert after["state"] == "active"
        assert call_client.number(after, "pictures", "wrong_size") == (
            call_client.number(after, "pictures", "count")
        )

    async def test_should_hang_up_and_forget_everything_when_reset(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.start()
            await client.wait_for_pictures(1)
            async with client.http.post("/_control/reset") as response:
                assert response.status == 200
            threads = media_threads()
            async with client.http.get("/_control/skydive/sessions") as response:
                sessions = (await response.json())["sessions"]
            await pilot_client.until(lambda: client.channel.readyState == "closed")

        assert sessions == []
        assert threads == []
