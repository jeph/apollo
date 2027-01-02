from __future__ import annotations

import pytest

from apollo_dev.mac.guest import measure_cost

_ASSERTIONS = """
Assertion status system-wide:
   PreventUserIdleSystemSleep     1
Listed by owning process:
   pid 5(coreaudiod): [0x1] 9:07 PreventUserIdleSystemSleep named: "com.apple.audio.A"
\tCreated for PID: 835.
\tResources: audio-in BlackHole2ch_UID
   pid 835(Apollo Dev): [0x6e0] 09:06:58 NoDisplaySleepAssertion named: "Live"
   pid 552(coreaudiod): [0x3d2] 09:07:47 BackgroundTask named: "other"
\tCreated for PID: 835.
   pid 84(powerd): [0x3d3] 09:07:47 PreventUserIdleSystemSleep named: "Display is on"
"""


class TestKeepingAwake:
    def test_should_name_what_the_app_and_macos_for_it_hold(self) -> None:
        assert measure_cost.keeping_awake(_ASSERTIONS, 835) == [
            "PreventUserIdleSystemSleep: com.apple.audio.A",
            "NoDisplaySleepAssertion: Live",
        ]

    def test_should_leave_out_what_others_hold(self) -> None:
        assert measure_cost.keeping_awake(_ASSERTIONS, 83) == []


class TestUsesSound:
    def test_should_tell_sound_from_other_reasons_to_stay_awake(self) -> None:
        held = measure_cost.keeping_awake(_ASSERTIONS, 835)

        assert measure_cost.uses_sound(held)
        assert not measure_cost.uses_sound(["NoDisplaySleepAssertion: Live"])


class TestProcessorSeconds:
    @pytest.mark.parametrize(
        ("clock", "expected"),
        [("0:00.07", 0.07), ("62:03.50", 3723.5), (" 1:02:03.5", 3723.5)],
    )
    def test_should_read_the_time_of_a_process(
        self, clock: str, expected: float
    ) -> None:
        assert measure_cost.processor_seconds(clock) == pytest.approx(expected)
