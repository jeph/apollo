from __future__ import annotations

import dataclasses
import enum
import itertools
import math
import statistics
from typing import TYPE_CHECKING, Literal, Protocol

if TYPE_CHECKING:
    from collections.abc import Callable, Sequence

DEFAULT_REPEATS = 5
MIN_REPEATS = 3
DEFAULT_SECONDS = 10
MIN_SECONDS = 10
MAX_SECONDS = 60
DEFAULT_HAT = "santa"
NO_HAT = "none"
_MINUTE = 60

_REFRESHES_PER_SECOND = 60

# This many pauses in a row that are this much shorter than his longest ones are a
# blink or a move. An extra frame now and then only makes one or two.
_MOVE = 3
_SHORT = 0.6
_DECILES = 10

# In refreshes. Asleep he waits for four.
_BLINK_PAUSE = 2

# Builds that take turns suffer alike from other work on the computer.
_LOAD_BORNE_IN_TURN = 8

_ROUNDING = 1e-6

type Verdict = Literal["equal", "worse", "better", "unclear"]


class NotComparableError(ValueError):
    pass


class Situation(enum.StrEnum):
    REST = "rest"
    IN_APOLLO = "in-apollo"
    ASLEEP = "asleep"
    BATTERY_SAVER = "battery-saver"
    NO_ANIMATIONS = "no-animations"
    SILENT_CALL = "silent-call"
    TALKING = "talking"

    @property
    def is_rest(self) -> bool:
        return self in {Situation.REST, Situation.IN_APOLLO}

    @property
    def is_call(self) -> bool:
        return self in {Situation.SILENT_CALL, Situation.TALKING}


@dataclasses.dataclass(frozen=True)
class Frame:
    at: float
    main_ms: float
    render_ms: float | None


@dataclasses.dataclass(frozen=True)
class Dump:
    """What he allocated while drawing since the dump before."""

    at: float
    objects: int
    bytes: int


@dataclasses.dataclass(frozen=True)
class Drawing:
    """His frames, and the processor time of the app in and between them."""

    frames: tuple[Frame, ...]
    main_ms: float
    all_ms: float


@dataclasses.dataclass(frozen=True)
class Allocations:
    """When he showed a frame, what he allocated, and the app's other Java memory."""

    shown: tuple[float, ...]
    dumps: tuple[Dump, ...]
    other_main_bytes: int
    other_bytes: int


class Tracer(Protocol):
    def record_drawing(self, seconds: int) -> Drawing: ...

    def record_allocations(self, seconds: int) -> Allocations: ...


@dataclasses.dataclass(frozen=True)
class Sample:
    """One repetition. What belongs to a frame is missing if he drew none.

    Only at rest his blinks and moves are kept apart. The rest of the app is counted
    on all threads, but in a call on the main one, because others work on the sound.
    """

    frames_per_minute: float
    wanted_frames_per_minute: float
    objects_per_frame: float | None
    bytes_per_frame: float | None
    main_ms_per_frame: float | None
    render_ms_per_frame: float | None
    moving_frames_per_minute: float | None
    moving_objects_per_frame: float | None
    other_kb_per_minute: float
    other_ms_per_minute: float
    host_load: float


@dataclasses.dataclass(frozen=True)
class Setup:
    """What a report is about. Builds measured in turn share the session."""

    session: str
    apk_sha256: str
    app_version: str
    android: str
    hat: str
    seconds: int
    host_cores: int


@dataclasses.dataclass(frozen=True)
class Report:
    setup: Setup
    situations: dict[Situation, tuple[Sample, ...]]


@dataclasses.dataclass(frozen=True)
class Options:
    repeats: int = DEFAULT_REPEATS
    seconds: int = DEFAULT_SECONDS
    hat: str = DEFAULT_HAT
    situations: tuple[Situation, ...] = tuple(Situation)


@dataclasses.dataclass(frozen=True)
class Metric:
    """A change up to the tolerance is noise, as runs of the same build showed.

    Two runs at different times only compare if the computer wasn't busier than this.
    """

    title: str
    read: Callable[[Sample], float | None]
    tolerance: float
    most_load_per_core: float
    trust: str
    least_change: float = 0


METRICS = (
    Metric(
        "objects/frame",
        lambda sample: sample.objects_per_frame,
        tolerance=0.02,
        most_load_per_core=math.inf,
        trust="exact. Every Java object that he makes while drawing",
    ),
    Metric(
        "bytes/frame",
        lambda sample: sample.bytes_per_frame,
        tolerance=0.02,
        most_load_per_core=math.inf,
        trust="exact, for the same objects. Native and graphics memory isn't in it",
    ),
    Metric(
        "wanted frames/min",
        lambda sample: sample.wanted_frames_per_minute,
        tolerance=0.03,
        most_load_per_core=4,
        trust="good. Without blinks, moves and the time that he was held up",
    ),
    Metric(
        "frames/min",
        lambda sample: sample.frames_per_minute,
        tolerance=0.3,
        most_load_per_core=1,
        trust="rough. The computer's load and his choice of moves change it",
    ),
    Metric(
        "main ms/frame",
        lambda sample: sample.main_ms_per_frame,
        tolerance=0.15,
        most_load_per_core=1,
        trust="only between builds measured in turn. A phone takes another time",
    ),
    Metric(
        "render ms/frame",
        lambda sample: sample.render_ms_per_frame,
        tolerance=0.15,
        most_load_per_core=1,
        trust="as above, and the emulator leaves the GPU's work to the computer",
    ),
    Metric(
        "moving frames/min",
        lambda sample: sample.moving_frames_per_minute,
        tolerance=0.1,
        most_load_per_core=4,
        trust="good, for how often he draws while he blinks or moves at rest",
    ),
    Metric(
        "moving objects/frame",
        lambda sample: sample.moving_objects_per_frame,
        tolerance=0.05,
        most_load_per_core=4,
        trust="rough, because every move makes other ones",
    ),
    Metric(
        "other KB/min",
        lambda sample: sample.other_kb_per_minute,
        tolerance=0.3,
        most_load_per_core=4,
        trust="rough. Java memory of the app outside his drawing",
        least_change=20,
    ),
    Metric(
        "other ms/min",
        lambda sample: sample.other_ms_per_minute,
        tolerance=0.5,
        most_load_per_core=0.5,
        trust="rough. Processor time of the app outside his drawing",
        least_change=60,
    ),
)


@dataclasses.dataclass(frozen=True)
class Spread:
    median: float
    low: float
    high: float


@dataclasses.dataclass(frozen=True)
class Comparison:
    situation: Situation
    metric: Metric
    before: Spread | None
    after: Spread | None
    verdict: Verdict


def sample(
    situation: Situation,
    drawing: Drawing,
    allocated: Allocations,
    seconds: int,
    host_load: float,
) -> Sample:
    frames = drawing.frames
    objects, size = _allocated_per_frame(allocated)
    rendered = [frame.render_ms for frame in frames if frame.render_ms is not None]
    pauses = _pauses([frame.at for frame in frames])
    is_at_rest = situation.is_rest
    calm, moving = _split_moves(pauses) if is_at_rest else (pauses, [])
    other_ms = (drawing.main_ms if situation.is_call else drawing.all_ms) - sum(
        frame.main_ms if situation.is_call else frame.main_ms + (frame.render_ms or 0)
        for frame in frames
    )
    other_bytes = (
        allocated.other_main_bytes if situation.is_call else allocated.other_bytes
    )
    per_minute = _MINUTE / seconds
    return Sample(
        frames_per_minute=len(frames) * per_minute,
        wanted_frames_per_minute=_wanted_rate(calm),
        objects_per_frame=objects,
        bytes_per_frame=size,
        main_ms_per_frame=_median([frame.main_ms for frame in frames]),
        render_ms_per_frame=_median(rendered),
        moving_frames_per_minute=_wanted_rate(moving) if moving else None,
        moving_objects_per_frame=(
            None
            if objects is None or not is_at_rest
            else _moving_objects(allocated, objects)
        ),
        other_kb_per_minute=other_bytes / 1000 * per_minute,
        other_ms_per_minute=other_ms * per_minute,
        host_load=host_load,
    )


def is_lively(frames: Sequence[Frame]) -> bool:
    """Whether he draws several frames in a row as fast as only a blink or a move does.

    Awake he blinks every few seconds, and asleep never.
    """
    pauses = _pauses([frame.at for frame in frames])
    return any(
        is_fast and len(list(run)) >= _MOVE
        for is_fast, run in itertools.groupby(pauses, lambda it: it <= _BLINK_PAUSE)
    )


def spread(samples: Sequence[Sample], metric: Metric) -> Spread | None:
    values = _values(samples, metric)
    if not values:
        return None
    return Spread(statistics.median(values), min(values), max(values))


def compare(before: Report, after: Report) -> tuple[Comparison, ...]:
    _require_same_setup(before, after)
    return tuple(
        Comparison(
            situation,
            metric,
            spread(samples, metric),
            spread(after.situations[situation], metric),
            _judge(before, after, situation, metric),
        )
        for situation, samples in before.situations.items()
        for metric in METRICS
    )


def _highest_load_per_core(
    before: Report, after: Report, situation: Situation
) -> float:
    samples = (*before.situations[situation], *after.situations[situation])
    return max(item.host_load for item in samples) / before.setup.host_cores


def _require_same_setup(before: Report, after: Report) -> None:
    pairs = (
        ("Android", before.setup.android, after.setup.android),
        ("hat", before.setup.hat, after.setup.hat),
        ("number of seconds", before.setup.seconds, after.setup.seconds),
        ("number of cores", before.setup.host_cores, after.setup.host_cores),
        ("set of situations", [*before.situations], [*after.situations]),
    )
    for name, was, is_now in pairs:
        if was != is_now:
            msg = f"The files were recorded with another {name}: {was} and {is_now}."
            raise NotComparableError(msg)


def _judge(
    before: Report, after: Report, situation: Situation, metric: Metric
) -> Verdict:
    was = _values(before.situations[situation], metric)
    is_now = _values(after.situations[situation], metric)
    if not was and not is_now:
        return "equal"
    if not was or not is_now:
        return "unclear"
    if before.setup.session == after.setup.session and len(was) == len(is_now):
        verdict = _judge_pairs(was, is_now, metric)
        most_load = _LOAD_BORNE_IN_TURN * metric.most_load_per_core
        is_busy = _highest_load_per_core(before, after, situation) > most_load
        return "unclear" if is_busy and verdict != "equal" else verdict
    if _highest_load_per_core(before, after, situation) > metric.most_load_per_core:
        return "unclear"
    return _judge_ranges(was, is_now, metric)


def _judge_pairs(
    before: Sequence[float], after: Sequence[float], metric: Metric
) -> Verdict:
    """Compare what was measured one right after the other, under about the same load.

    All pairs have to agree on a change. If they don't and are far apart, a change
    could hide in the noise. Memory has no noise, only samples that went wrong, which
    the median leaves out.
    """
    allowed = _noise(before, metric)
    changes = [is_now - was for was, is_now in zip(before, after, strict=True)]
    change = statistics.median(changes)
    if change > allowed and min(changes) > 0:
        return "worse"
    if change < -allowed and max(changes) < 0:
        return "better"
    if math.isinf(metric.most_load_per_core):
        distance = abs(statistics.median(after) - statistics.median(before))
    else:
        distance = statistics.median(map(abs, changes))
    return "equal" if distance <= allowed else "unclear"


def _judge_ranges(
    before: Sequence[float], after: Sequence[float], metric: Metric
) -> Verdict:
    """Only a change beyond the noise of both runs counts, so their ranges are apart."""
    change = statistics.median(after) - statistics.median(before)
    is_small = abs(change) <= _noise(before, metric)
    if is_small or (min(after) <= max(before) and max(after) >= min(before)):
        return "equal"
    return "worse" if change > 0 else "better"


def _noise(before: Sequence[float], metric: Metric) -> float:
    return max(metric.least_change, metric.tolerance * statistics.median(before))


def _values(samples: Sequence[Sample], metric: Metric) -> list[float]:
    return [value for item in samples if (value := metric.read(item)) is not None]


def _wanted_rate(pauses: Sequence[int]) -> float:
    """How often he draws if nothing holds him up, which only makes a pause longer."""
    if not pauses:
        return 0
    usual = statistics.mode(pauses)
    wanted = sum(min(pause, usual) for pause in pauses)
    return _MINUTE * _REFRESHES_PER_SECOND * len(pauses) / wanted


def _split_moves(pauses: Sequence[int]) -> tuple[list[int], list[int]]:
    """Tell calm frames from blinks and moves, which he makes whenever he likes."""
    moves = _are_moves(pauses)
    return (
        [pause for pause, is_move in zip(pauses, moves, strict=True) if not is_move],
        list(itertools.compress(pauses, moves)),
    )


def _are_moves(pauses: Sequence[int]) -> list[bool]:
    return [
        is_short and len(run) >= _MOVE for is_short, run in _runs(pauses) for _ in run
    ]


def _allocated_per_frame(allocated: Allocations) -> tuple[float | None, float | None]:
    """Take the usual interval. Android misses the start of the first dump."""
    counted = [
        (frames, dump)
        for before, dump in itertools.pairwise(allocated.dumps)
        if (frames := sum(before.at < at <= dump.at for at in allocated.shown))
    ]
    return (
        _usual([(frames, dump.objects) for frames, dump in counted]),
        _usual([(frames, dump.bytes) for frames, dump in counted]),
    )


def _usual(allocated: Sequence[tuple[int, int]]) -> float | None:
    """Find what a frame usually allocates, given the frames and sizes of intervals.

    A dump in the middle of a frame can count that frame in the wrong interval. So the
    answer is the one that explains most intervals with at most one frame too many or
    too few. If none explains several, it is the median.
    """

    def explained(per_frame: float) -> int:
        if not per_frame:
            return 0
        return sum(
            abs(size / per_frame - frames) < 1 + _ROUNDING
            and abs(size / per_frame - round(size / per_frame)) < _ROUNDING
            for frames, size in allocated
        )

    candidates = [size / frames for frames, size in allocated]
    best = max(candidates, key=explained, default=0)
    return best if explained(best) > 1 else _median(candidates)


def _moving_objects(allocated: Allocations, calm_objects: float) -> float | None:
    """Count what the calm frames don't explain. Dumps don't start with a move."""
    first, *dumps = allocated.dumps
    moves = [False, *_are_moves(_pauses(allocated.shown))]
    counted = [
        is_move
        for at, is_move in zip(allocated.shown, moves, strict=True)
        if first.at < at <= dumps[-1].at
    ]
    moving = sum(counted)
    if not moving:
        return None
    objects = sum(dump.objects for dump in dumps)
    return (objects - calm_objects * (len(counted) - moving)) / moving


def _runs(pauses: Sequence[int]) -> list[tuple[bool, list[int]]]:
    """Group the pauses by whether they are clearly shorter than his longest ones."""
    if len(pauses) < _DECILES:
        return [(False, list(pauses))] if pauses else []
    usual_longest = statistics.quantiles(pauses, n=_DECILES)[-1]
    groups = itertools.groupby(pauses, lambda it: it < _SHORT * usual_longest)
    return [(is_short, list(run)) for is_short, run in groups]


def _pauses(times: Sequence[float]) -> list[int]:
    """Measure the time between two frames in refreshes of the screen."""
    return [
        max(1, round((after - before) * _REFRESHES_PER_SECOND))
        for before, after in itertools.pairwise(times)
    ]


def _median(values: Sequence[float]) -> float | None:
    return statistics.median(values) if values else None
