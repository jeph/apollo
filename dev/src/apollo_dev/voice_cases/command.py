from __future__ import annotations

import asyncio
import contextlib
import dataclasses
import pathlib
import signal
import tempfile
import time
from typing import TYPE_CHECKING, TextIO

from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.voice_cases import (
    delivery_adapter,
    domain,
    judge,
    look_adapter,
    performance,
    report,
    schemas,
    speech_adapter,
    start_adapter,
    telling_adapter,
    webrtc_adapter,
)

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping, Sequence

_CALLS_AT_ONCE = 2
_BUILT_IN_PICTURES = pathlib.Path(__file__).parent / "screens"


def hold_calls(
    url: str,
    options: domain.Options,
    out: TextIO,
    on_over: Callable[[str], None] = lambda _: None,
) -> int:
    cases = _chosen_cases(options)
    setup = start_adapter.VoiceSetup(
        None if options.instructions is None else _read(options.instructions),
        options.model,
        options.voice,
    )
    start = start_adapter.PluginStart(url, setup)
    texts = [
        step.text
        for case in cases
        for step in case.steps
        if isinstance(step, domain.Say)
    ]
    try:
        speech = speech_adapter.speak(texts, options.speaker)
    except performance.CallFailedError as error:
        print(error, file=out)
        return 1
    folder = options.output or pathlib.Path(tempfile.mkdtemp(prefix="voice-cases-"))
    folder.mkdir(parents=True, exist_ok=True)
    results = _Results(folder, out)
    judge = telling_adapter.PluginJudge(url)
    look = look_adapter.PluginLooks(url).look
    pictures = (
        _BUILT_IN_PICTURES
        if options.cases_file is None
        else options.cases_file.resolve().parent
    )
    calls = _Calls(start, judge, speech, look, pictures, results, on_over)
    signal.signal(signal.SIGINT, signal.default_int_handler)
    signal.signal(signal.SIGTERM, lambda *_: signal.raise_signal(signal.SIGINT))
    with contextlib.suppress(KeyboardInterrupt):
        asyncio.run(calls.hold_all(cases, options.runs))
    return results.summarize(expected=len(cases) * options.runs)


def judge_again(folder: pathlib.Path, options: domain.Options, out: TextIO) -> int:
    cases = {case.name: case for case in _chosen_cases(options)}
    results = _Results(folder, out)
    for path in sorted(folder.glob("*.json")):
        recording = schemas.parse_recording(_read(path))
        if recording.case in cases:
            run = int(path.stem.rpartition("-")[2])
            results.add(cases[recording.case], run, recording)
    return results.summarize()


@dataclasses.dataclass(frozen=True)
class _Calls:
    start: start_adapter.PluginStart
    judge: telling_adapter.PluginJudge
    speech: Mapping[str, bytes]
    look: delivery_adapter.Look
    pictures: pathlib.Path
    results: _Results
    on_over: Callable[[str], None]
    places: asyncio.Semaphore = dataclasses.field(
        default_factory=lambda: asyncio.Semaphore(_CALLS_AT_ONCE)
    )

    async def hold_all(self, cases: Sequence[domain.Case], runs: int) -> None:
        async with asyncio.TaskGroup() as tasks:
            for run in range(1, runs + 1):
                for case in cases:
                    tasks.create_task(self._hold(case, run))

    async def _hold(self, case: domain.Case, run: int) -> None:
        call_ids: list[str] = []

        async def exchange(offer_sdp: str) -> str:
            call = await self.start.start(offer_sdp, case.history)
            call_ids.append(call.call_id)
            return call.answer_sdp

        async with self.places:
            recording = await performance.Performance(
                case,
                webrtc_adapter.AiortcPhone(exchange, self.speech),
                delivery_adapter.AppDelivery(
                    self.judge.was_told, self.look, self.pictures
                ),
                now=time.monotonic,
                sleep=asyncio.sleep,
            ).perform()
        self.results.keep(case, run, recording)
        if recording.is_over:
            for call_id in call_ids:
                self.on_over(call_id)


class _Results:
    def __init__(self, folder: pathlib.Path, out: TextIO) -> None:
        self._folder = folder
        self._out = out
        self._recordings: list[domain.Recording] = []
        self._verdicts: dict[tuple[str, int], domain.Verdict] = {}

    def keep(self, case: domain.Case, run: int, recording: domain.Recording) -> None:
        path = self._folder / f"{case.name}-{run}.json"
        path.write_text(schemas.format_recording(recording), "utf-8")
        self.add(case, run, recording)

    def add(self, case: domain.Case, run: int, recording: domain.Recording) -> None:
        verdict = judge.judge(case, recording)
        self._recordings.append(recording)
        self._verdicts[case.name, run] = verdict
        path = self._folder / f"{case.name}-{run}.txt"
        path.write_text(report.transcript(case, recording, verdict), "utf-8")
        self._print(f"{case.name} {run}: {verdict.result}")
        for reason in verdict.reasons:
            self._print(f"    {reason}")

    def summarize(self, expected: int = 1) -> int:
        if not self._verdicts:
            self._print("No call was held.")
            return 1
        minutes = report.seconds_used(self._recordings) / 60
        self._print("")
        self._print(report.table(self._verdicts))
        self._print("")
        self._print(f"{minutes:.1f} minutes of calls. Recordings: {self._folder}")
        results = [verdict.result for verdict in self._verdicts.values()]
        return 0 if set(results) == {"pass"} and len(results) >= expected else 1

    def _print(self, line: str) -> None:
        print(line, file=self._out, flush=True)


def _chosen_cases(options: domain.Options) -> tuple[domain.Case, ...]:
    cases = (
        schemas.built_in_cases()
        if options.cases_file is None
        else schemas.parse_cases(_read(options.cases_file))
    )
    by_name = {case.name: case for case in cases}
    if unknown := [name for name in options.names if name not in by_name]:
        msg = f"Unknown case {', '.join(unknown)}. Choose from {', '.join(by_name)}."
        raise fakes_domain.SchemaError(msg)
    return tuple(by_name[name] for name in dict.fromkeys(options.names)) or cases


def _read(path: pathlib.Path) -> str:
    try:
        return path.read_text("utf-8")
    except OSError as error:
        msg = f"Failed to read {str(path)!r}: {error}"
        raise fakes_domain.SchemaError(msg) from error
