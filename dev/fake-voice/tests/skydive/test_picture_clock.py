from __future__ import annotations

import pytest
from aiortc import rtp

from apollo_fake_voice.skydive import picture_clock

REPORTED_NTP_MS = 4_007_750_000_250


@pytest.mark.parametrize(
    ("reported_at", "taken_at", "ms_after_report"),
    [
        (900_000, 945_000, 500),
        (900_000, 891_000, -100),
        (2**32 - 45_000, 45_000, 1_000),
        (45_000, 2**32 - 45_000, -1_000),
    ],
    ids=["after the report", "before it", "after a wrap", "before a wrap"],
)
def test_should_date_a_picture_by_the_report_of_the_sender(
    reported_at: int, taken_at: int, ms_after_report: int
) -> None:
    report = rtp.RtcpSenderInfo(
        ntp_timestamp=(4_007_750_000 << 32) + (1 << 30),
        rtp_timestamp=reported_at,
        packet_count=1,
        octet_count=1,
    )

    taken_ntp_ms = picture_clock.ntp_ms(taken_at, report)

    assert taken_ntp_ms == REPORTED_NTP_MS + ms_after_report
