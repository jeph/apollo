from __future__ import annotations

import pytest

from apollo_dev.voice_cases import spoken_text


class TestSpokenText:
    @pytest.mark.parametrize(
        ("spoken", "words"),
        [
            ("at eight fifteen", ("at", "8", "15")),
            ("At 8:15!", ("at", "8", "15")),
            ("nine o\N{RIGHT SINGLE QUOTATION MARK}clock", ("9", "oclock")),
            ("at 8:00", ("at", "8")),
            ("five forty-four", ("5", "44")),
            ("forty-eight gigabytes", ("48", "gigabytes")),
            ("two hundred twelve euros", ("212", "euros")),
            ("nine thirty nine", ("9", "39")),
            ("ten five", ("10", "5")),
            ("Café Ñandú", ("cafe", "nandu")),
        ],
    )
    def test_should_read_spoken_and_written_words_alike(
        self, spoken: str, words: tuple[str, ...]
    ) -> None:
        assert spoken_text.words_of(spoken) == words

    @pytest.mark.parametrize(
        ("spoken", "phrase", "is_said"),
        [
            ("six minutes on foot", "six minute", True),
            ("about six... two minutes", "six minute", False),
            ("until 17", "7", False),
            ("at eight fifty", "8:15", False),
        ],
    )
    def test_should_find_whole_phrases_only(
        self, spoken: str, phrase: str, *, is_said: bool
    ) -> None:
        assert spoken_text.says(spoken_text.words_of(spoken), phrase) is is_said
