from __future__ import annotations

import dataclasses
import itertools

import pytest

from apollo_dev.pip import cost_domain

_SECONDS = 10
_SETUP = cost_domain.Setup("one", "apk", "0.1.0", "17", "santa", _SECONDS, host_cores=8)
_ASLEEP = cost_domain.Situation.ASLEEP
_REST = cost_domain.Situation.REST
_TALKING = cost_domain.Situation.TALKING
_BREATH = 7 / 60


def _frames(*gaps: float) -> tuple[cost_domain.Frame, ...]:
    return tuple(
        cost_domain.Frame(at, 0.5, 1.5) for at in itertools.accumulate((0.0, *gaps))
    )


def _asleep_frames(rate: int) -> tuple[cost_domain.Frame, ...]:
    return tuple(
        cost_domain.Frame(second + index / rate, 0.5, 1.5)
        for second in range(10)
        for index in range(rate)
    )


_WITH_AN_EXTRA_FRAME_A_SECOND = _frames(*(*(1 / 15,) * 14, 1 / 60, 3 / 60) * 10)


def _sample(
    frames: tuple[cost_domain.Frame, ...] = (),
    dumps: tuple[cost_domain.Dump, ...] = (),
    *,
    situation: cost_domain.Situation = _ASLEEP,
    load: float = 4,
    other: float = 0,
) -> cost_domain.Sample:
    """Let the main thread and the others each do this much between the frames."""
    main_ms = sum(frame.main_ms for frame in frames)
    drawing_ms = sum(frame.main_ms + (frame.render_ms or 0) for frame in frames)
    return cost_domain.sample(
        situation,
        cost_domain.Drawing(frames, main_ms + other, drawing_ms + 2 * other),
        cost_domain.Allocations(
            tuple(frame.at for frame in frames),
            dumps,
            round(other * 1000),
            round(other * 2000),
        ),
        _SECONDS,
        load,
    )


def _report(
    *samples: cost_domain.Sample,
    situation: cost_domain.Situation = _ASLEEP,
    setup: cost_domain.Setup = _SETUP,
) -> cost_domain.Report:
    return cost_domain.Report(setup, {situation: samples})


def _verdicts(before: cost_domain.Report, after: cost_domain.Report) -> dict[str, str]:
    return {
        item.metric.title: item.verdict for item in cost_domain.compare(before, after)
    }


class TestSample:
    def test_should_count_nothing_per_frame_while_he_stands_still(self) -> None:
        sample = _sample()

        assert sample.frames_per_minute == 0
        assert sample.objects_per_frame is None
        assert sample.main_ms_per_frame is None

    def test_should_ignore_intervals_that_android_did_not_record_from_the_start(
        self,
    ) -> None:
        late = cost_domain.Dump(0.99, objects=40, bytes=1000)
        whole = [
            cost_domain.Dump(second + 0.99, objects=15 * 24, bytes=15 * 680)
            for second in range(1, 4)
        ]
        without_frames = cost_domain.Dump(1.995, objects=24, bytes=680)

        sample = _sample(
            _asleep_frames(15), (late, whole[0], without_frames, *whole[1:])
        )

        assert (sample.objects_per_frame, sample.bytes_per_frame) == (24, 680)

    def test_should_see_through_dumps_in_the_middle_of_a_frame(self) -> None:
        objects = [frames * 26 for frames in (0, 14, 14, 14, 15, 15, 16, 14)]
        dumps = tuple(
            cost_domain.Dump(second + 0.99, count, count)
            for second, count in enumerate(objects)
        )

        sample = _sample(_asleep_frames(15), dumps)

        assert sample.objects_per_frame == 26

    def test_should_keep_his_moves_apart_at_rest(self) -> None:
        breathing = (_BREATH,) * 30
        move = (1 / 30,) * 60

        sample = _sample(_frames(*breathing, *move, *breathing), situation=_REST)

        assert sample.wanted_frames_per_minute == pytest.approx(60 * 60 / 7)
        assert sample.moving_frames_per_minute == 30 * 60

    def test_should_tell_the_memory_of_his_moves_from_the_calm_frames(self) -> None:
        calm = (_BREATH,) * 30
        frames = _frames(*calm, *(1 / 30,) * 60, *calm)
        ends = [half / 2 + 0.01 for half in range(19)]
        moving = range(31, 91)

        sample = _sample(
            frames,
            tuple(
                cost_domain.Dump(
                    end,
                    objects=sum(
                        30 if index in moving else 24
                        for index, frame in enumerate(frames)
                        if end - 0.5 < frame.at <= end
                    ),
                    bytes=0,
                )
                for end in ends
            ),
            situation=_REST,
        )

        assert sample.objects_per_frame == 24
        assert sample.moving_objects_per_frame == pytest.approx(30)

    def test_should_count_faster_frames_while_he_talks(self) -> None:
        usual = (1 / 30,) * 225
        faster = (1 / 60,) * 150

        before = _sample(_frames(*usual, *usual), situation=_TALKING)
        after = _sample(_frames(*usual, *faster), situation=_TALKING)

        assert before.wanted_frames_per_minute == 30 * 60
        assert after.wanted_frames_per_minute > 35 * 60

    def test_should_count_all_threads_but_only_the_main_one_in_a_call(self) -> None:
        asleep = _sample(_asleep_frames(15), other=10)
        talking = _sample(_asleep_frames(15), situation=_TALKING, other=10)

        assert asleep.other_ms_per_minute == pytest.approx(120)
        assert asleep.other_kb_per_minute == pytest.approx(120)
        assert talking.other_ms_per_minute == pytest.approx(60)
        assert talking.other_kb_per_minute == pytest.approx(60)

    def test_should_not_count_the_time_that_he_was_held_up(self) -> None:
        sample = _sample(_frames(*(*(1 / 15,) * 14, 0.4) * 10))

        assert sample.wanted_frames_per_minute == 15 * 60

    def test_should_count_an_extra_frame_between_the_usual_ones(self) -> None:
        sample = _sample(_WITH_AN_EXTRA_FRAME_A_SECOND)

        assert sample.wanted_frames_per_minute == 16 * 60


class TestLiveliness:
    def test_should_notice_a_single_blink(self) -> None:
        frames = _frames(*(0.117,) * 30, *(0.033,) * 4, *(0.117,) * 30)

        assert cost_domain.is_lively(frames)

    def test_should_not_take_even_breathing_for_a_move(self) -> None:
        assert not cost_domain.is_lively(_frames(*(0.066, 0.067) * 100))

    def test_should_not_take_even_breathing_for_a_move_on_a_busy_computer(
        self,
    ) -> None:
        assert not cost_domain.is_lively(_frames(*(*(0.067,) * 4, 0.3) * 20))

    def test_should_not_take_an_extra_frame_every_second_for_a_move(self) -> None:
        second = (*(0.067,) * 14, 0.017, 0.05)

        assert not cost_domain.is_lively(_frames(*second * 10))

    def test_should_not_call_a_still_picture_lively(self) -> None:
        assert not cost_domain.is_lively(())


def _asleep(*rates: int, load: float = 4, session: str = "one") -> cost_domain.Report:
    return _report(
        *(_sample(_asleep_frames(rate), load=load) for rate in rates),
        setup=dataclasses.replace(_SETUP, session=session),
    )


class TestBuildsMeasuredInTurn:
    def test_should_notice_an_extra_frame_every_second_on_a_busy_computer(
        self,
    ) -> None:
        usual = _asleep(15, 15, 15, load=90)
        more = _report(*[_sample(_WITH_AN_EXTRA_FRAME_A_SECOND, load=90)] * 3)

        assert _verdicts(usual, more)["wanted frames/min"] == "worse"
        assert _verdicts(more, usual)["wanted frames/min"] == "better"
        assert _verdicts(more, more)["wanted frames/min"] == "equal"

    def test_should_compare_pair_by_pair_when_the_load_changes(self) -> None:
        before = _asleep(12, 15, 20)
        after = _asleep(15, 20, 30)

        assert _verdicts(before, after)["wanted frames/min"] == "worse"

    def test_should_not_trust_slower_frames_on_an_overloaded_computer(self) -> None:
        slow = tuple(
            dataclasses.replace(frame, main_ms=0.7) for frame in _asleep_frames(15)
        )

        def compare(load: float) -> str:
            after = _report(*[_sample(slow, load=load)] * 3)
            return _verdicts(_asleep(15, 15, 15, load=load), after)["main ms/frame"]

        assert compare(load=40) == "worse"
        assert compare(load=90) == "unclear"

    def test_should_say_when_a_change_could_hide_in_the_noise(self) -> None:
        verdicts = _verdicts(_asleep(15, 12, 15), _asleep(12, 15, 12))

        assert verdicts["wanted frames/min"] == "unclear"

    def test_should_notice_that_he_no_longer_stands_still(self) -> None:
        before = _report(*[_sample()] * 3)

        verdicts = _verdicts(before, _asleep(1, 1, 1))

        assert verdicts["frames/min"] == "worse"
        assert verdicts["wanted frames/min"] == "worse"

    def test_should_notice_work_without_any_frame(self) -> None:
        idle = _report(*[_sample()] * 3)
        ticking = _report(*[_sample(other=20)] * 3)

        verdicts = _verdicts(idle, ticking)

        assert verdicts["other ms/min"] == "worse"
        assert verdicts["other KB/min"] == "worse"

    def test_should_not_call_what_only_one_build_has_equal(self) -> None:
        verdicts = _verdicts(_report(*[_sample()] * 3), _asleep(15, 15, 15))

        assert verdicts["main ms/frame"] == "unclear"

    def test_should_leave_out_memory_that_was_counted_wrongly_once(self) -> None:
        def allocate(*objects: int) -> cost_domain.Report:
            return _report(
                *(
                    _sample(
                        _asleep_frames(15),
                        (
                            cost_domain.Dump(0.99, 0, 0),
                            cost_domain.Dump(1.99, 15 * count, 15 * 624),
                        ),
                    )
                    for count in objects
                )
            )

        verdicts = _verdicts(allocate(21, 36, 21), allocate(21, 21, 23))

        assert verdicts["objects/frame"] == "equal"

    def test_should_notice_one_more_object_in_a_frame(self) -> None:
        def allocate(objects: int) -> cost_domain.Report:
            dumps = (
                cost_domain.Dump(0.99, 0, 0),
                cost_domain.Dump(1.99, 15 * objects, 15 * 680),
            )
            return _report(*[_sample(_asleep_frames(15), dumps)] * 3)

        verdicts = _verdicts(allocate(24), allocate(25))

        assert verdicts["objects/frame"] == "worse"
        assert verdicts["bytes/frame"] == "equal"


class TestBuildsMeasuredAtDifferentTimes:
    def test_should_call_changes_within_the_spread_equal(self) -> None:
        verdicts = _verdicts(_asleep(12, 15, 20), _asleep(15, 20, 30, session="two"))

        assert set(verdicts.values()) == {"equal"}

    def test_should_notice_a_change_beyond_the_spread(self) -> None:
        verdicts = _verdicts(_asleep(12, 15, 15), _asleep(20, 20, 30, session="two"))

        assert verdicts["wanted frames/min"] == "worse"

    def test_should_not_judge_times_of_a_busy_computer(self) -> None:
        verdicts = _verdicts(
            _asleep(15, 15, 15), _asleep(15, 15, 15, load=9, session="two")
        )

        assert {
            title for title, verdict in verdicts.items() if verdict == "unclear"
        } == {
            "frames/min",
            "main ms/frame",
            "render ms/frame",
            "other ms/min",
        }

    def test_should_refuse_files_about_different_hats(self) -> None:
        bare = dataclasses.replace(_SETUP, hat="none")

        with pytest.raises(cost_domain.NotComparableError, match="another hat"):
            cost_domain.compare(_report(_sample()), _report(_sample(), setup=bare))

    def test_should_refuse_files_about_different_situations(self) -> None:
        with pytest.raises(cost_domain.NotComparableError, match="situations"):
            cost_domain.compare(_report(_sample()), _report(_sample(), situation=_REST))
