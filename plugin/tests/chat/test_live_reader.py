from __future__ import annotations

import dataclasses

from apollo_plugin.chat import attachments, domain, history, live_reader, talk
from apollo_plugin.live import call_context, earlier_chat

_USER = call_context.Speaker.USER
_VOICE = call_context.Speaker.VOICE


class _Store:
    def __init__(self, *messages: history.HistoryMessage) -> None:
        self._messages = messages

    async def read_conversation_history(
        self,
        conversation_id: str,
        *,
        after_id: int | None = None,
        before_id: int | None = None,
        limit: int | None = None,
    ) -> tuple[history.HistoryMessage, ...] | None:
        assert (conversation_id, after_id, before_id) == ("trip", None, None)
        assert limit is not None
        return self._messages[-limit:] or None


def _user(text: str) -> history.HistoryMessage:
    return history.HistoryMessage(1, domain.MessageRole.USER, text, 17)


def _hermes(text: str) -> history.HistoryMessage:
    return history.HistoryMessage(2, domain.MessageRole.ASSISTANT, text, 18)


async def _lines(*messages: history.HistoryMessage) -> list[tuple[str, str]]:
    chat = await live_reader.HistoryChatReader(_Store(*messages)).read_latest("trip")
    return [(line.writer.value, line.text) for line in chat.lines]


class TestReadingTheEarlierChat:
    async def test_should_read_typed_messages_as_they_are(self) -> None:
        assert await _lines(_user("When do we fly?"), _hermes("On **Friday**.")) == [
            ("user", "When do we fly?"),
            ("assistant", "On **Friday**."),
        ]

    async def test_should_read_what_was_said_instead_of_the_joined_request(
        self,
    ) -> None:
        spoken = dataclasses.replace(
            _user("Delete the mail. Yes."),
            spoken_lines=(
                talk.SpokenLine(_USER, "Delete the mail."),
                talk.SpokenLine(_VOICE, "The one from Tom?"),
                talk.SpokenLine(_USER, "Yes.", is_request=True),
            ),
        )

        assert await _lines(spoken) == [
            ("user", "Delete the mail."),
            ("assistant", "The one from Tom?"),
            ("user", "Yes."),
        ]

    async def test_should_read_the_end_of_a_call_after_the_answer_it_follows(
        self,
    ) -> None:
        answer = dataclasses.replace(
            _hermes("Done."), spoken_lines=(talk.SpokenLine(_USER, "Thanks!"),)
        )

        assert await _lines(answer) == [("assistant", "Done."), ("user", "Thanks!")]

    async def test_should_name_files_that_the_voice_cannot_see(self) -> None:
        photo = attachments.Attachment("a", "Ticket.pdf", "application/pdf", 1)

        assert await _lines(dataclasses.replace(_user(""), attachments=(photo,))) == [
            ("user", "[File: Ticket.pdf]")
        ]

    async def test_should_name_files_that_were_sent_after_some_talk(self) -> None:
        photo = attachments.Attachment("a", "Ticket.pdf", "application/pdf", 1)
        sent = dataclasses.replace(
            _user("Is this right?"),
            attachments=(photo,),
            spoken_lines=(
                talk.SpokenLine(_VOICE, "Send me the ticket."),
                talk.SpokenLine(_USER, "Is this right?", is_request=True),
            ),
        )

        assert await _lines(sent) == [
            ("assistant", "Send me the ticket."),
            ("user", "Is this right?"),
            ("user", "[File: Ticket.pdf]"),
        ]

    async def test_should_find_nothing_in_a_chat_hermes_does_not_know(self) -> None:
        reader = live_reader.HistoryChatReader(_Store())

        assert await reader.read_latest("trip") == earlier_chat.EarlierChat()

    async def test_should_know_when_there_are_more_messages_than_it_reads(self) -> None:
        reader = live_reader.HistoryChatReader(
            _Store(*[_user("Hi")] * (earlier_chat.MAX_LINES + 1))
        )

        chat = await reader.read_latest("trip")

        assert (len(chat.lines), chat.is_complete) == (earlier_chat.MAX_LINES, False)
