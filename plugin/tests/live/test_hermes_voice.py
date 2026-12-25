from __future__ import annotations

import sys
import types

import pytest

from apollo_plugin.live import hermes_voice


class TestReadingTheVoiceInstructions:
    @pytest.mark.parametrize(
        ("config", "expected"),
        [
            (
                {"voice": {"instructions": "\n Sei locker. 😎\nSprich langsam.\n"}},
                "Sei locker. 😎\nSprich langsam.",
            ),
            ({"voice": {"instructions": " \n"}}, None),
            ({"voice": {"instructions": None}}, None),
            ({"voice": {"instructions": ["Be brief."]}}, None),
            ({"voice": {"beep_enabled": True}}, None),
            ({"voice": None}, None),
            ({}, None),
        ],
        ids=[
            "text",
            "only spaces",
            "null",
            "not text",
            "not set",
            "empty voice section",
            "no voice section",
        ],
    )
    def test_should_return_only_text_that_says_something(
        self,
        monkeypatch: pytest.MonkeyPatch,
        config: dict[str, object],
        expected: str | None,
    ) -> None:
        module = types.ModuleType("hermes_cli.config")
        vars(module).update(load_config_readonly=lambda: config)
        monkeypatch.setitem(sys.modules, module.__name__, module)

        assert hermes_voice.read_instructions() == expected
