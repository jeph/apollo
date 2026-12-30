from __future__ import annotations

import array
import asyncio
import io
import socket
import wave

import pytest

from apollo_fake_voice import main
from apollo_fake_voice.calls import desk, webrtc_adapter
from tests.calls import call_client

BOOKING = "Canto da Vila has a table for two at 8:15."


def heard_request(**more: object) -> call_client.Message:
    return {
        "steps": [
            {"do": "transcribe", "text": "Find me a table."},
            {"do": "hand_over"},
        ],
        **more,
    }


async def ended_by(client: call_client.CallClient) -> object:
    async with asyncio.timeout(10):
        while True:
            call = await client.inspect()
            if call["state"] == "ended":
                return call["ended_by"]
            await asyncio.sleep(0.02)


class TestUnscriptedCall:
    async def test_should_hand_over_what_it_hears_and_speak_the_result_once(
        self,
    ) -> None:
        async with call_client.client_at_fake() as client:
            await client.call()
            await client.speak()
            delegation = await client.hand_off()
            await client.wait_for_turns("assistant", 1)
            client.append(delegation, BOOKING)
            said = await client.wait_for_turns("assistant", 2)
            loudest = client.loudest
            client.send({"type": "session.close"})
            [closed] = await client.wait_for("session.closed")

        assert client.said_by("user") == [
            " Please find me a table for two tonight, around eight."
        ]
        assert said == [" I'm on it.", f" {BOOKING}"]
        assert loudest > 0.05
        assert closed["reason"] == "client_request"

    async def test_should_stay_silent_until_the_user_speaks(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.call()
            await asyncio.sleep(0.5)

        assert [event["type"] for event in client.events] == ["session.started"]
        assert client.loudest < 0.001

    async def test_should_not_send_audio_for_the_time_before_the_connection(
        self,
    ) -> None:
        async with call_client.client_at_fake() as client:
            await client.call(connect_delay_seconds=2)
            await asyncio.sleep(0.5)

        assert 0 < client.audio_seconds < 1.5

    async def test_should_hand_over_again_when_the_user_speaks_again(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.call()
            await client.speak()
            await client.wait_for_turns("assistant", 1)
            await client.speak()
            created = await client.wait_for("delegation.created", 2)

        assert [
            call_client.field(event, "item", "handoff_id") for event in created
        ] == [
            "handoff_1",
            "handoff_2",
        ]

    async def test_should_stop_talking_when_the_user_starts(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue({"steps": [{"do": "say", "text": "one two " * 20}]})
            await client.call()
            await client.wait_for("output_transcript.added", 5)
            await client.speak()
            [said] = await client.wait_for_turns("assistant", 1)

        assert 4 < len(said.split()) < 40


class TestScriptedHearing:
    async def test_should_wait_for_speech_and_for_its_end(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue({"hears": ["First request.", "Second request."]})
            await client.call()
            for count in (1, 2):
                await client.speak()
                await client.wait_for_turns("assistant", count)

        assert client.said_by("user") == [" First request.", " Second request."]

    async def test_should_wait_for_a_time_without_any_speech(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue(
                {
                    "steps": [
                        {"do": "wait", "seconds": 2},
                        {"do": "transcribe", "text": "Olá, 你好 👋🏽"},
                    ]
                }
            )
            await client.call()
            await client.wait_until(lambda: client.heard().endswith("👋🏽"))

        assert [client.heard()] == [" Olá, 你好 👋🏽"]

    async def test_should_go_on_once_for_each_cue(self) -> None:
        steps = [
            {"do": "wait_for_cue"},
            {"do": "transcribe", "text": "First."},
            {"do": "wait_for_cue"},
            {"do": "transcribe", "text": "Second."},
            {"do": "wait_for_cue"},
            {"do": "transcribe", "text": "Never."},
        ]
        async with call_client.client_at_fake() as client:
            await client.queue({"steps": steps})
            async with client.http.post("/_control/cue") as too_early:
                await client.call()
            for _ in range(2):
                await client.http.post("/_control/cue")
            await client.wait_until(lambda: client.heard().endswith("Second."))

        assert (too_early.status, client.heard()) == (404, " First. Second.")

    async def test_should_hand_over_two_requests_at_once(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue(
                {
                    "steps": [
                        {"do": "transcribe", "text": "Book a table and check rain."},
                        {
                            "do": "hand_over",
                            "requests": ["Book a table.", "Check the rain."],
                            "say": None,
                        },
                    ]
                }
            )
            await client.call()
            first, second = await client.wait_for("delegation.created", 2)
            for event, answer in ((second, "Dry all day."), (first, BOOKING)):
                client.append(call_client.field(event, "item", "id"), answer)
            await client.wait_for("delegation.context.appended", 2)
            await client.wait_until(
                lambda: "".join(client.said_by("assistant")).endswith(BOOKING)
            )

        assert [
            call_client.field(event, "item", "content") for event in (first, second)
        ] == [
            [{"type": "input_text", "text": "Book a table."}],
            [{"type": "input_text", "text": "Check the rain."}],
        ]
        assert "".join(client.said_by("assistant")) == f" Dry all day. {BOOKING}"


class TestScriptedResults:
    async def test_should_confirm_an_ignored_result_without_speaking_it(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue(heard_request(results=[{"do": "ignore"}]))
            await client.call()
            delegation = await client.hand_off()
            await client.wait_for_turns("assistant", 1)
            client.append(delegation, "Lost.")
            await client.wait_for("delegation.context.appended")
            client.append(delegation, "Told.")
            said = await client.wait_for_turns("assistant", 2)

        assert said == [" I'm on it.", " Told."]

    async def test_should_confirm_progress_without_speaking_it(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue(heard_request())
            await client.call()
            delegation = await client.hand_off()
            await client.wait_for_turns("assistant", 1)
            client.append(delegation, "Still looking.", channel="commentary")
            await client.wait_for("delegation.context.appended")
            client.append(delegation, "Told.")
            said = await client.wait_for_turns("assistant", 2)

        assert said == [" I'm on it.", " Told."]

    async def test_should_cut_a_result_off_when_the_user_interrupts(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue(
                heard_request(
                    results=[
                        {"do": "cut_off", "after_words": 2, "user_says": "Never mind."}
                    ]
                )
            )
            await client.call()
            delegation = await client.hand_off()
            await client.wait_for_turns("assistant", 1)
            client.append(delegation, BOOKING)
            said = await client.wait_for_turns("assistant", 2)
            await client.wait_until(lambda: client.heard().endswith("mind."))

        assert said[1] == " Canto da"
        assert client.heard() == " Find me a table. Never mind."

    async def test_should_finish_a_result_the_user_talks_over(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue(
                heard_request(
                    results=[{"do": "talk_over", "user_says": "What was that?"}]
                )
            )
            await client.call()
            delegation = await client.hand_off()
            await client.wait_for_turns("assistant", 1)
            client.append(delegation, BOOKING)
            said = await client.wait_for_turns("assistant", 2)

        kinds = [event["type"] for event in client.events]
        overlap = kinds.index("input_transcript.added", kinds.index("turn.done"))
        assert said[1] == f" {BOOKING}"
        assert client.heard() == " Find me a table. What was that?"
        assert "output_transcript.added" in kinds[overlap:]

    async def test_should_speak_news_that_belongs_to_no_request(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue({"steps": []})
            await client.call()
            client.send(
                {
                    "type": "session.context.append",
                    "content": [
                        {
                            "type": "input_text",
                            "text": "Tell the user now: Your parcel is here.",
                        }
                    ],
                }
            )
            said = await client.wait_for_turns("assistant", 1)

        assert len(client.of_kind("session.context.appended")) == 1
        assert said == [" Your parcel is here."]


class TestCallEnding:
    async def test_should_end_the_call_from_its_side(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue(
                heard_request(
                    steps=[
                        {"do": "transcribe", "text": "Find me a table."},
                        {"do": "hand_over", "say": None},
                        {"do": "wait_for_result"},
                        {"do": "end", "reason": "expired"},
                    ]
                )
            )
            await client.call()
            client.append(await client.hand_off(), BOOKING)
            [closed] = await client.wait_for("session.closed")
            await client.wait_until(lambda: client.said_by("assistant") != [])
            reason = await ended_by(client)
            async with asyncio.timeout(5):
                await client.hung_up.wait()

        assert client.said_by("assistant") == [f" {BOOKING}"]
        assert closed["reason"] == "expired"
        assert reason == "expired"

    async def test_should_vanish_without_telling_the_client(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue(
                {"steps": [{"do": "wait", "seconds": 1}, {"do": "drop"}]}
            )
            await client.call()
            reason = await ended_by(client)
            await asyncio.sleep(0.5)
            still_unaware = (client.peer.connectionState, client.channel.readyState)

        assert reason == "dropped"
        assert client.of_kind("session.closed") == []
        assert still_unaware == ("connected", "open")

    async def test_should_notice_that_the_client_left(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.call()
            await client.peer.close()
            reason = await ended_by(client)

        assert reason == "client_left"

    async def test_should_give_up_on_a_client_that_never_connects(
        self, caplog: pytest.LogCaptureFixture
    ) -> None:
        settings = webrtc_adapter.MediaSettings(connect_timeout_seconds=0.1)
        async with call_client.client_at_fake(settings) as client:
            async with await client.dial() as response:
                assert response.status == 201
            reason = await ended_by(client)

        assert reason == "never_connected"
        assert "A call never connected (ICE: " in caplog.text


class TestReset:
    async def test_should_release_the_port_when_reset_twice_at_once(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.call()
            answer = client.peer.remoteDescription.sdp
            address, port = next(
                line.split(" ")[4:6]
                for line in answer.splitlines()
                if line.startswith("a=candidate:") and ":" not in line.split(" ")[4]
            )
            await asyncio.gather(
                client.http.post("/_control/reset"),
                client.http.post("/_control/reset"),
            )
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
                probe.bind((address, int(port)))

    async def test_should_not_let_a_starting_call_survive(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.peer.setLocalDescription(await client.peer.createOffer())
            offer = desk.Offer(
                client.peer.localDescription.sdp, call_client.SESSION, {}
            )
            voice_desk = desk.VoiceDesk(
                webrtc_adapter.WebRtcConnector(call_client.FAST),
                main.SystemClock(),
                main.RandomIdGenerator(),
            )
            starting = asyncio.create_task(voice_desk.start(offer))
            await asyncio.sleep(0)
            await voice_desk.reset()
            with pytest.raises(desk.HungUpWhileStartingError):
                await starting

        assert voice_desk.calls == []


class TestInspection:
    async def test_should_show_what_the_client_sent(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue({"steps": []})
            await client.call()
            await client.speak(0.4)
            client.send({"type": "session.commentary.append", "event_id": "mine"})
            [error] = await client.wait_for("error")
            call = await client.inspect()

        assert call["state"] == "active"
        assert call["session"] == call_client.SESSION
        assert call_client.field(call, "received", 0, "message") == {
            "type": "session.commentary.append",
            "event_id": "mine",
        }
        assert call_client.field(error, "error", "event_id") == "mine"
        assert call_client.field(error, "error", "param") == "type"
        assert 0.2 < call_client.number(call, "audio", "speech_seconds") < 0.7
        assert call_client.number(call, "audio", "loudest_level") > 0.05

    async def test_should_keep_the_audio_it_received(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue({"steps": []})
            await client.call()
            await client.speak(0.4)
            await asyncio.sleep(0.2)
            call = await client.inspect()
            path = f"/_control/calls/{call['id']}/audio"
            async with client.http.get(path) as response:
                recording = await response.read()
            async with client.http.get("/_control/calls/rtc_u0_x/audio") as response:
                unknown = response.status

        with wave.open(io.BytesIO(recording)) as wav:
            samples = array.array("h", wav.readframes(wav.getnframes()))
            seconds = wav.getnframes() / wav.getframerate()
        loud = sum(abs(sample) > 1_000 for sample in samples) / wav.getframerate()
        assert response.content_type == "application/json"
        assert unknown == 404
        assert wav.getnchannels() == 1
        assert seconds == pytest.approx(
            call_client.number(call, "audio", "seconds"), abs=0.3
        )
        assert 0.2 < loud < 0.7
