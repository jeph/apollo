from __future__ import annotations

import pathlib
import tempfile
from typing import TYPE_CHECKING, TextIO

import pydantic

from apollo_dev.live_scenes import domain, rehearsal, report
from apollo_dev.live_scenes import scenes as script

if TYPE_CHECKING:
    from collections.abc import Callable, Sequence

    from apollo_dev.live_scenes import stage

_RESULTS = pydantic.TypeAdapter(dict[str, domain.Result])


def list_scenes(out: TextIO) -> int:
    print(report.scene_list(script.CHAPTERS), file=out)
    return 0


def play_scenes(
    serial: str,
    ports: stage.Ports,
    read_load: Callable[[], float],
    options: domain.Options,
    out: TextIO,
) -> int:
    scenes = _choose(options.names)
    folder = options.output or pathlib.Path(tempfile.mkdtemp(prefix="live-scenes-"))
    folder.mkdir(parents=True, exist_ok=True)
    results = _Results(folder, out)
    rehearsal.Rehearsal(serial, ports, read_load, folder, results.add).play(scenes)
    return results.summarize([scene.name for scene in scenes])


def _choose(names: Sequence[str]) -> tuple[domain.Scene | domain.OpenScene, ...]:
    scenes = tuple(scene for chapter in script.CHAPTERS for scene in chapter.scenes)
    unknown = set(names) - {scene.name for scene in scenes}
    if unknown:
        msg = f"Unknown scenes: {', '.join(sorted(unknown))}."
        raise domain.UnknownSceneError(msg)
    return tuple(scene for scene in scenes if not names or scene.name in names)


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
