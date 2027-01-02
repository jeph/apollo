from __future__ import annotations

from apollo_dev.mac.guest import set_up_sound

_MADE_UP: set[int | None] = {7, 8}


class TestRefusal:
    def test_should_refuse_outside_a_vm_even_without_a_microphone(self) -> None:
        reason = set_up_sound.refusal(is_vm=False, microphones=set(), made_up=set())

        assert reason == "This only runs inside a VM."

    def test_should_refuse_a_vm_that_has_a_real_microphone(self) -> None:
        reason = set_up_sound.refusal(
            is_vm=True, microphones={7, 8, 9}, made_up=_MADE_UP
        )

        assert reason is not None
        assert "real microphone" in reason

    def test_should_accept_a_vm_with_no_microphone_but_its_own(self) -> None:
        for microphones in (set[int](), {7}, {7, 8}):
            assert (
                set_up_sound.refusal(
                    is_vm=True, microphones=microphones, made_up=_MADE_UP
                )
                is None
            )
