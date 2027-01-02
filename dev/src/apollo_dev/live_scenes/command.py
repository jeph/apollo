from __future__ import annotations

import dataclasses
import pathlib
import tempfile
from typing import TYPE_CHECKING, TextIO

import pydantic

from apollo_dev.live_scenes import domain, mac_stage, rehearsal, report, stage
from apollo_dev.live_scenes import scenes as script

if TYPE_CHECKING:
    from collections.abc import Callable, Sequence

    from apollo_dev.device import domain as device_domain
    from apollo_dev.live_scenes import shared_stage

_RESULTS = pydantic.TypeAdapter(dict[str, domain.Result])


def list_scenes(out: TextIO) -> int:
    print(report.scene_list(script.CHAPTERS), file=out)
    return 0


def play_on_android(
    serial: str,
    ports: stage.Ports,
    read_load: Callable[[], float],
    options: domain.Options,
    out: TextIO,
) -> int:
    scenes = [scene for chapter in script.CHAPTERS for scene in chapter.on_android()]
    return _play(
        _choose(scenes, options.names),
        lambda name, folder: stage.Stage(serial, ports, name, folder),
        _Session(ports.clock, read_load, options, out),
    )


def play_on_mac(
    ports: mac_stage.Ports,
    read_load: Callable[[], float],
    options: domain.Options,
    out: TextIO,
) -> int:
    scenes = [scene for chapter in script.CHAPTERS for scene in chapter.on_mac()]
    return _play(
        _choose(scenes, options.names),
        lambda name, folder: mac_stage.MacStage(ports, name, folder),
        _Session(ports.clock, read_load, options, out),
    )


@dataclasses.dataclass(frozen=True)
class _Session:
    clock: device_domain.Clock
    read_load: Callable[[], float]
    options: domain.Options
    out: TextIO


def _play[S: shared_stage.SharedStage](
    scenes: Sequence[domain.Scene[S] | domain.OpenScene],
    build_stage: Callable[[str, pathlib.Path], S],
    session: _Session,
) -> int:
    folder = session.options.output or pathlib.Path(
        tempfile.mkdtemp(prefix="live-scenes-")
    )
    folder.mkdir(parents=True, exist_ok=True)
    results = _Results(folder, session.out)
    rehearsal.Rehearsal(
        lambda name: build_stage(name, folder),
        session.clock,
        session.read_load,
        folder,
        results.add,
    ).play(scenes)
    return results.summarize([scene.name for scene in scenes])


def _choose[T: domain.AnyScene](scenes: Sequence[T], names: Sequence[str]) -> list[T]:
    unknown = set(names) - {scene.name for scene in scenes}
    if unknown:
        msg = f"Unknown scenes here: {', '.join(sorted(unknown))}."
        raise domain.UnknownSceneError(msg)
    return [scene for scene in scenes if not names or scene.name in names]


class _Results:
    """Keeps results of earlier runs in the folder, so scenes can be repeated."""

    def __init__(self, folder: pathlib.Path, out: TextIO) -> None:
        self._file = folder / "results.json"
        self._table = folder / "results.md"
        self._out = out
        self._results = (
            _RESULTS.validate_json(self._file.read_bytes())
            if self._file.exists()
            else {}
        )

    def add(self, result: domain.Result) -> None:
        self._results[result.name] = result
        self._file.write_bytes(_RESULTS.dump_json(self._results, indent=2))
        self._table.write_text(report.table(script.CHAPTERS, self._results))
        line = f"{result.outcome:12}  {result.name}  {result.reason}".rstrip()
        print(line, file=self._out, flush=True)

    def summarize(self, names: Sequence[str]) -> int:
        print(self._table, file=self._out)
        return int(any(self._results[name].outcome == "failed" for name in names))
