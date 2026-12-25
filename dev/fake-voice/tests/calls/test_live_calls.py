from __future__ import annotations

import array
import asyncio
import io
import socket
import wave

import pytest

from apollo_fake_voice import main
from apollo_fake_voice.calls import desk, webrtc_adapter
from tests.calls import phone as phones

BOOKING = "Canto da Vila has a table for two at 8:15."


def heard_request(**more: object) -> phones.Message:
    return {
        "steps": [
            {"do": "transcribe", "text": "Find me a table."},
            {"do": "hand_over"},
        ],
        **more,
    }


async def ended_by(phone: phones.Phone) -> object:
    async with asyncio.timeout(10):
        while True:
            call = await phone.inspect()
            if call["state"] == "ended":
                return call["ended_by"]
            await asyncio.sleep(0.02)


class TestUnscriptedCall:
    async def test_should_hand_over_what_it_hears_and_speak_the_result_once(
        self,
    ) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.call()
            await phone.speak()
            delegation = await phone.hand_off()
            await phone.wait_for_turns("assistant", 1)
            phone.append(delegation, BOOKING)
            said = await phone.wait_for_turns("assistant", 2)
            loudest = phone.loudest
            phone.send({"type": "session.close"})
            [closed] = await phone.wait_for("session.closed")

        assert phone.said_by("user") == [
            " Please find me a table for two tonight, around eight."
        ]
        assert said == [" I'm on it.", f" {BOOKING}"]
        assert loudest > 0.05
        assert closed["reason"] == "client_request"

    async def test_should_stay_silent_until_the_user_speaks(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.call()
            await asyncio.sleep(0.5)

        assert [event["type"] for event in phone.events] == ["session.started"]
        assert phone.loudest < 0.001

    async def test_should_not_send_audio_for_the_time_before_the_connection(
        self,
    ) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.call(connect_delay_seconds=2)
            await asyncio.sleep(0.5)

        assert 0 < phone.audio_seconds < 1.5

    async def test_should_hand_over_again_when_the_user_speaks_again(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.call()
            await phone.speak()
            await phone.wait_for_turns("assistant", 1)
            await phone.speak()
            created = await phone.wait_for("delegation.created", 2)

        assert [phones.field(event, "item", "handoff_id") for event in created] == [
            "handoff_1",
            "handoff_2",
        ]

    async def test_should_stop_talking_when_the_user_starts(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue({"steps": [{"do": "say", "text": "one two " * 20}]})
            await phone.call()
            await phone.wait_for("output_transcript.added", 5)
            await phone.speak()
            [said] = await phone.wait_for_turns("assistant", 1)

        assert 4 < len(said.split()) < 40


class TestScriptedHearing:
    async def test_should_wait_for_speech_and_for_its_end(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue({"hears": ["First request.", "Second request."]})
            await phone.call()
            for count in (1, 2):
                await phone.speak()
                await phone.wait_for_turns("assistant", count)

        assert phone.said_by("user") == [" First request.", " Second request."]

    async def test_should_wait_for_a_time_without_any_speech(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue(
                {
                    "steps": [
                        {"do": "wait", "seconds": 2},
                        {"do": "transcribe", "text": "Olá, 你好 👋🏽"},
                    ]
                }
            )
            await phone.call()
            await phone.wait_until(lambda: phone.heard().endswith("👋🏽"))

        assert [phone.heard()] == [" Olá, 你好 👋🏽"]

    async def test_should_go_on_once_for_each_cue(self) -> None:
        steps = [
            {"do": "wait_for_cue"},
            {"do": "transcribe", "text": "First."},
            {"do": "wait_for_cue"},
            {"do": "transcribe", "text": "Second."},
            {"do": "wait_for_cue"},
            {"do": "transcribe", "text": "Never."},
        ]
        async with phones.phone_at_fake() as phone:
            await phone.queue({"steps": steps})
            async with phone.http.post("/_control/cue") as too_early:
                await phone.call()
            for _ in range(2):
                await phone.http.post("/_control/cue")
            await phone.wait_until(lambda: phone.heard().endswith("Second."))

        assert (too_early.status, phone.heard()) == (404, " First. Second.")

    async def test_should_hand_over_two_requests_at_once(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue(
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
            await phone.call()
            first, second = await phone.wait_for("delegation.created", 2)
            for event, answer in ((second, "Dry all day."), (first, BOOKING)):
                phone.append(phones.field(event, "item", "id"), answer)
            await phone.wait_for("delegation.context.appended", 2)
            await phone.wait_until(
                lambda: "".join(phone.said_by("assistant")).endswith(BOOKING)
            )

        assert [
            phones.field(event, "item", "content") for event in (first, second)
        ] == [
            [{"type": "input_text", "text": "Book a table."}],
            [{"type": "input_text", "text": "Check the rain."}],
        ]
        assert "".join(phone.said_by("assistant")) == f" Dry all day. {BOOKING}"


class TestScriptedResults:
    async def test_should_confirm_an_ignored_result_without_speaking_it(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue(heard_request(results=[{"do": "ignore"}]))
            await phone.call()
            delegation = await phone.hand_off()
            await phone.wait_for_turns("assistant", 1)
            phone.append(delegation, "Lost.")
            await phone.wait_for("delegation.context.appended")
            phone.append(delegation, "Told.")
            said = await phone.wait_for_turns("assistant", 2)

        assert said == [" I'm on it.", " Told."]

    async def test_should_confirm_progress_without_speaking_it(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue(heard_request())
            await phone.call()
            delegation = await phone.hand_off()
            await phone.wait_for_turns("assistant", 1)
            phone.append(delegation, "Still looking.", channel="commentary")
            await phone.wait_for("delegation.context.appended")
            phone.append(delegation, "Told.")
            said = await phone.wait_for_turns("assistant", 2)

        assert said == [" I'm on it.", " Told."]

    async def test_should_cut_a_result_off_when_the_user_interrupts(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue(
                heard_request(
                    results=[
                        {"do": "cut_off", "after_words": 2, "user_says": "Never mind."}
                    ]
                )
            )
            await phone.call()
            delegation = await phone.hand_off()
            await phone.wait_for_turns("assistant", 1)
            phone.append(delegation, BOOKING)
            said = await phone.wait_for_turns("assistant", 2)
            await phone.wait_until(lambda: phone.heard().endswith("mind."))

        assert said[1] == " Canto da"
        assert phone.heard() == " Find me a table. Never mind."

    async def test_should_finish_a_result_the_user_talks_over(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue(
                heard_request(
                    results=[{"do": "talk_over", "user_says": "What was that?"}]
                )
            )
            await phone.call()
            delegation = await phone.hand_off()
            await phone.wait_for_turns("assistant", 1)
            phone.append(delegation, BOOKING)
            said = await phone.wait_for_turns("assistant", 2)

        kinds = [event["type"] for event in phone.events]
        overlap = kinds.index("input_transcript.added", kinds.index("turn.done"))
        assert said[1] == f" {BOOKING}"
        assert phone.heard() == " Find me a table. What was that?"
        assert "output_transcript.added" in kinds[overlap:]

    async def test_should_speak_news_that_belongs_to_no_request(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue({"steps": []})
            await phone.call()
            phone.send(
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
            said = await phone.wait_for_turns("assistant", 1)

        assert len(phone.of_kind("session.context.appended")) == 1
        assert said == [" Your parcel is here."]


class TestCallEnding:
    async def test_should_end_the_call_from_its_side(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue(
                heard_request(
                    steps=[
                        {"do": "transcribe", "text": "Find me a table."},
                        {"do": "hand_over", "say": None},
                        {"do": "wait_for_result"},
                        {"do": "end", "reason": "expired"},
                    ]
                )
            )
            await phone.call()
            phone.append(await phone.hand_off(), BOOKING)
            [closed] = await phone.wait_for("session.closed")
            await phone.wait_until(lambda: phone.said_by("assistant") != [])
            reason = await ended_by(phone)
            async with asyncio.timeout(5):
                await phone.hung_up.wait()

        assert phone.said_by("assistant") == [f" {BOOKING}"]
        assert closed["reason"] == "expired"
        assert reason == "expired"

    async def test_should_vanish_without_telling_the_client(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue({"steps": [{"do": "wait", "seconds": 1}, {"do": "drop"}]})
            await phone.call()
            reason = await ended_by(phone)
            await asyncio.sleep(0.5)
            still_unaware = (phone.peer.connectionState, phone.channel.readyState)

        assert reason == "dropped"
        assert phone.of_kind("session.closed") == []
        assert still_unaware == ("connected", "open")

    async def test_should_notice_that_the_client_left(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.call()
            await phone.peer.close()
            reason = await ended_by(phone)

        assert reason == "client_left"

    async def test_should_give_up_on_a_client_that_never_connects(
        self, caplog: pytest.LogCaptureFixture
    ) -> None:
        settings = webrtc_adapter.MediaSettings(connect_timeout_seconds=0.1)
        async with phones.phone_at_fake(settings) as phone:
            async with await phone.dial() as response:
                assert response.status == 201
            reason = await ended_by(phone)

        assert reason == "never_connected"
        assert "A call never connected (ICE: " in caplog.text


class TestReset:
    async def test_should_release_the_port_when_reset_twice_at_once(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.call()
            answer = phone.peer.remoteDescription.sdp
            address, port = next(
                line.split(" ")[4:6]
                for line in answer.splitlines()
                if line.startswith("a=candidate:") and ":" not in line.split(" ")[4]
            )
            await asyncio.gather(
                phone.http.post("/_control/reset"),
                phone.http.post("/_control/reset"),
            )
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
                probe.bind((address, int(port)))

    async def test_should_not_let_a_starting_call_survive(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.peer.setLocalDescription(await phone.peer.createOffer())
            offer = desk.Offer(phone.peer.localDescription.sdp, phones.SESSION, {})
            voice_desk = desk.VoiceDesk(
                webrtc_adapter.WebRtcConnector(phones.FAST),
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
        async with phones.phone_at_fake() as phone:
            await phone.queue({"steps": []})
            await phone.call()
            await phone.speak(0.4)
            phone.send({"type": "session.commentary.append", "event_id": "mine"})
            [error] = await phone.wait_for("error")
            call = await phone.inspect()

        assert call["state"] == "active"
        assert call["session"] == phones.SESSION
        assert phones.field(call, "received", 0, "message") == {
            "type": "session.commentary.append",
            "event_id": "mine",
        }
        assert phones.field(error, "error", "event_id") == "mine"
        assert phones.field(error, "error", "param") == "type"
        assert 0.2 < phones.number(call, "audio", "speech_seconds") < 0.7
        assert phones.number(call, "audio", "loudest_level") > 0.05

    async def test_should_keep_the_audio_it_received(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue({"steps": []})
            await phone.call()
            await phone.speak(0.4)
            await asyncio.sleep(0.2)
            call = await phone.inspect()
            path = f"/_control/calls/{call['id']}/audio"
            async with phone.http.get(path) as response:
                recording = await response.read()
            async with phone.http.get("/_control/calls/rtc_u0_x/audio") as response:
                unknown = response.status

        with wave.open(io.BytesIO(recording)) as wav:
            samples = array.array("h", wav.readframes(wav.getnframes()))
            seconds = wav.getnframes() / wav.getframerate()
        loud = sum(abs(sample) > 1_000 for sample in samples) / wav.getframerate()
        assert response.content_type == "application/json"
        assert unknown == 404
        assert wav.getnchannels() == 1
        assert seconds == pytest.approx(
            phones.number(call, "audio", "seconds"), abs=0.3
        )
        assert 0.2 < loud < 0.7
