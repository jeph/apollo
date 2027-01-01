from __future__ import annotations

import pytest

from apollo_dev.mac import keys
from apollo_dev.stack import domain as stack_domain


class TestParseChord:
    @pytest.mark.parametrize(
        ("text", "expected"),
        [
            ("escape", keys.Chord(53, ())),
            ("v", keys.Chord(9, ())),
            ("t", keys.Chord(17, ())),
            ("0", keys.Chord(29, ())),
            ("p", keys.Chord(35, ())),
            (".", keys.Chord(47, ())),
            ("Shift+Alt+Space", keys.Chord(49, ("shift", "alt"))),
            ("cmd+cmd+,", keys.Chord(43, ("cmd",))),
        ],
    )
    def test_should_find_keys_where_a_us_keyboard_has_them(
        self, text: str, expected: keys.Chord
    ) -> None:
        assert keys.parse_chord(text) == expected

    @pytest.mark.parametrize("text", ["", "cmd+", "cmd", "hyper", "é", "cmd+ab"])
    def test_should_name_the_keys_it_knows_when_one_is_missing(self, text: str) -> None:
        with pytest.raises(stack_domain.InvalidArgumentError, match="escape"):
            keys.parse_chord(text)

    def test_should_refuse_to_hold_an_ordinary_key(self) -> None:
        with pytest.raises(stack_domain.InvalidArgumentError, match="'a' in 'a\\+b'"):
            keys.parse_chord("a+b")
