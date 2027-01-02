from __future__ import annotations

import pytest

from apollo_fake_voice.skydive import pictures

PROMISED = pictures.Size(698, 1568)


class NoImage:
    def to_png(self) -> bytes:
        return b""


def seen(*times: int | None, size: pictures.Size = PROMISED) -> pictures.Pictures:
    all_seen = pictures.Pictures(PROMISED)
    for time in times:
        all_seen.add(pictures.Picture(0.0, size, 9_000, time), NoImage())
    return all_seen


def test_should_keep_the_first_picture_beside_the_latest() -> None:
    first, second, third = NoImage(), NoImage(), NoImage()
    all_seen = pictures.Pictures(PROMISED)
    for image in (first, second, third):
        all_seen.add(pictures.Picture(0.0, PROMISED, 9_000, None), image)

    assert all_seen.first_image is first
    assert all_seen.latest_image is third


def test_should_count_pictures_that_were_not_taken_later_than_the_one_before() -> None:
    all_seen = seen(None, 1_000, 1_200, 1_200, 1_100, 1_300)

    assert all_seen.undated == 1
    assert all_seen.out_of_order == 2


@pytest.mark.parametrize(
    ("seconds_ago", "taken"),
    [(0, 1_500), (0.1, 1_200), (0.3, 1_200), (0.31, 1_000), (60, 1_000)],
)
def test_should_know_which_picture_was_the_latest_back_then(
    seconds_ago: float, taken: int
) -> None:
    all_seen = seen(None, 1_000, 1_200, 1_500, None)

    assert all_seen.taken_ntp_ms(seconds_ago) == taken


def test_should_know_no_picture_before_one_has_a_time() -> None:
    assert seen(None).taken_ntp_ms(0) is None


@pytest.mark.parametrize(
    ("width", "height", "is_too_large"),
    [
        (2560, 1600, False),
        (2720, 1536, False),
        (1536, 2720, False),
        (2752, 1548, True),
        (2880, 1800, True),
    ],
)
def test_should_take_no_picture_that_the_real_one_broke_off_at(
    *, width: int, height: int, is_too_large: bool
) -> None:
    assert pictures.Size(width, height).is_too_large is is_too_large


def test_should_tell_by_the_clock_of_the_client_if_one_is_new_enough() -> None:
    all_seen = pictures.Pictures(PROMISED)
    for arrived_at, taken in ((1.1, 501_000), (1.3, 501_250), (2.9, 502_050)):
        picture = pictures.Picture(arrived_at, PROMISED, 9_000, taken)
        all_seen.add(picture, NoImage())

    assert all_seen.has_one_from(2.05)
    assert not all_seen.has_one_from(2.15)


def test_should_compare_the_size_of_every_picture_with_the_promise() -> None:
    assert seen(1_000, 1_200).wrong_size == 0
    assert seen(1_000, 1_200, size=pictures.Size(1568, 698)).wrong_size == 2
