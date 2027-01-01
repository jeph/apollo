from __future__ import annotations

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


def test_should_count_pictures_that_were_not_taken_later_than_the_one_before() -> None:
    all_seen = seen(None, 1_000, 1_200, 1_200, 1_100, 1_300)

    assert all_seen.undated == 1
    assert all_seen.out_of_order == 2


def test_should_compare_the_size_of_every_picture_with_the_promise() -> None:
    assert seen(1_000, 1_200).wrong_size == 0
    assert seen(1_000, 1_200, size=pictures.Size(1568, 698)).wrong_size == 2
