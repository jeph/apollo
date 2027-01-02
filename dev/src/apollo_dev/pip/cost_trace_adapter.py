"""Reads what Pip's frames cost from the traces that Android records by itself."""

from __future__ import annotations

import dataclasses
import pathlib
import tempfile
import uuid
from typing import TYPE_CHECKING, Protocol

from perfetto.trace_processor import api

from apollo_dev.device import domain as device_domain
from apollo_dev.pip import cost_domain

if TYPE_CHECKING:
    from collections.abc import Callable

_TRACE_FOLDER = "/data/misc/perfetto-traces"
_BUFFERS = "buffers { size_kb: 131072 fill_policy: DISCARD }"
_PROCESSES = (
    'data_sources { config { name: "linux.process_stats" '
    "process_stats_config { scan_all_processes_on_start: true } } }"
)
_SCHEDULE = (
    'ftrace_events: "sched/sched_switch" compact_sched { enabled: true } '
    'atrace_categories: "view"'
)

# The view category makes the framework allocate the names of its trace sections.
_ONLY_GRAPHICS = 'atrace_categories: "gfx"'
_EVERY_ALLOCATION = 1
_INTERVAL_MS = 500

_LOST = """
SELECT name, sum(value) AS lost FROM stats
WHERE value > 0 AND (severity = 'data_loss' OR name GLOB 'heapprofd_buffer_*')
GROUP BY name
"""
_PROCESS = "SELECT count() AS found FROM process WHERE name = '{app}'"
_SECTIONS = """
CREATE TABLE section AS
SELECT slice.id, slice.ts, slice.dur, slice.name, thread_track.utid
FROM slice
JOIN thread_track ON slice.track_id = thread_track.id
JOIN thread USING (utid)
JOIN process USING (upid)
WHERE process.name = '{app}' AND slice.dur > 0
"""
_BUSY = """
CREATE TABLE busy AS
SELECT section.id, sum(
  min(section.ts + section.dur, sched.ts + sched.dur) - max(section.ts, sched.ts)
) / 1e6 AS ms
FROM section JOIN sched ON sched.utid = section.utid
  AND sched.ts < section.ts + section.dur AND sched.ts + sched.dur > section.ts
WHERE section.name GLOB 'Choreographer#doFrame [0-9]*'
  OR section.name GLOB 'DrawFrames [0-9]*'
GROUP BY section.id
"""
_FRAMES = """
SELECT main.ts / 1e9 AS at, main_busy.ms AS main_ms, render_busy.ms AS render_ms
FROM section AS main
JOIN busy AS main_busy ON main_busy.id = main.id
LEFT JOIN section AS render
  ON render.name = replace(main.name, 'Choreographer#doFrame ', 'DrawFrames ')
LEFT JOIN busy AS render_busy ON render_busy.id = render.id
WHERE main.name GLOB 'Choreographer#doFrame [0-9]*' AND EXISTS (
  SELECT 1 FROM section AS draw
  WHERE draw.utid = main.utid AND draw.name GLOB 'draw-VRI*'
    AND draw.ts BETWEEN main.ts AND main.ts + main.dur
)
ORDER BY main.ts
"""
_SHOWN = """
SELECT ts AS at FROM section WHERE name GLOB 'eglSwapBuffers*' ORDER BY ts
"""
_STACKS = """
CREATE TABLE stack AS
WITH RECURSIVE above(leaf, id) AS (
  SELECT DISTINCT callsite_id, callsite_id FROM heap_profile_allocation
  UNION
  SELECT above.leaf, callsite.parent_id
  FROM above JOIN stack_profile_callsite AS callsite ON callsite.id = above.id
  WHERE callsite.parent_id IS NOT NULL
)
SELECT above.leaf AS callsite_id,
  max(frame.name = 'android.view.Choreographer.doFrame') AS is_drawing,
  max(frame.name = 'android.app.ActivityThread.main') AS is_main
FROM above
JOIN stack_profile_callsite AS callsite ON callsite.id = above.id
JOIN stack_profile_frame AS frame ON frame.id = callsite.frame_id
GROUP BY above.leaf
"""
_ALLOCATED = """
SELECT ts AS at, sum(count) AS objects, sum(size) AS bytes
FROM heap_profile_allocation JOIN stack USING (callsite_id)
WHERE size > 0 AND is_drawing
GROUP BY ts ORDER BY ts
"""
_ALLOCATED_OTHERWISE = """
SELECT ifnull(sum(size), 0) AS all_bytes,
  ifnull(sum(iif(is_main, size, 0)), 0) AS main_bytes
FROM heap_profile_allocation JOIN stack USING (callsite_id)
WHERE size > 0 AND NOT is_drawing
"""
_RAN = """
SELECT ifnull(sum(sched.dur), 0) / 1e6 AS all_ms,
  ifnull(sum(iif(thread.is_main_thread, sched.dur, 0)), 0) / 1e6 AS main_ms
FROM sched
JOIN thread USING (utid)
JOIN process USING (upid)
WHERE process.name = '{app}' AND sched.dur > 0
"""


class TraceDriver(Protocol):
    def shell(self, serial: str, command: str) -> str: ...

    def pull(self, serial: str, remote: str, output: pathlib.Path) -> None: ...


class _Trace:
    def __init__(self, processor: api.TraceProcessor, app: str) -> None:
        self._processor = processor
        self._app = app
        lost = [f"{row.name}: {row.lost}" for row in processor.query(_LOST)]
        if lost:
            msg = f"Android lost part of the trace ({', '.join(lost)})."
            raise device_domain.DeviceError(msg)
        if not next(processor.query(_PROCESS.format(app=app))).found:
            msg = f"{app} is not in the trace, so it isn't running."
            raise device_domain.DeviceError(msg)
        processor.query(_SECTIONS.format(app=app))

    def drawing(self) -> cost_domain.Drawing:
        self._processor.query(_BUSY)
        frames = tuple(
            cost_domain.Frame(row.at, row.main_ms, row.render_ms)
            for row in self._processor.query(_FRAMES)
        )
        ran = next(self._processor.query(_RAN.format(app=self._app)))
        return cost_domain.Drawing(frames, ran.main_ms, ran.all_ms)

    def allocations(self) -> cost_domain.Allocations:
        self._processor.query(_STACKS)
        shown = tuple(row.at / 1e9 for row in self._processor.query(_SHOWN))
        dumps = tuple(
            cost_domain.Dump(row.at / 1e9, row.objects, row.bytes)
            for row in self._processor.query(_ALLOCATED)
        )
        if shown and not dumps:
            msg = (
                f"Android recorded no memory of {self._app}. Either it isn't a dev "
                "build, or the computer is too busy."
            )
            raise device_domain.DeviceError(msg)
        otherwise = next(self._processor.query(_ALLOCATED_OTHERWISE))
        return cost_domain.Allocations(
            shown, dumps, otherwise.main_bytes, otherwise.all_bytes
        )


@dataclasses.dataclass(frozen=True)
class PerfettoTracer:
    driver: TraceDriver
    serial: str
    app: str

    def record_drawing(self, seconds: int) -> cost_domain.Drawing:
        return self._record(seconds, _ftrace(_SCHEDULE), _Trace.drawing)

    def record_allocations(self, seconds: int) -> cost_domain.Allocations:
        sources = f"{_ftrace(_ONLY_GRAPHICS)} {_java_heap(self.app)}"
        return self._record(seconds, sources, _Trace.allocations)

    def _record[Result](
        self, seconds: int, sources: str, read: Callable[[_Trace], Result]
    ) -> Result:
        config = f"{_BUFFERS} {_PROCESSES} {sources} duration_ms: {seconds * 1000}"
        remote = f"{_TRACE_FOLDER}/apollo-dev-{uuid.uuid4().hex}.pftrace"
        with tempfile.TemporaryDirectory(prefix="pip-cost-") as folder:
            local = pathlib.Path(folder) / "trace"
            try:
                self.driver.shell(
                    self.serial, f"echo '{config}' | perfetto --txt -c - -o {remote}"
                )
                self.driver.pull(self.serial, remote, local)
            finally:
                self.driver.shell(self.serial, f"rm -f {remote}")
            with api.TraceProcessor(trace=str(local)) as processor:
                return read(_Trace(processor, self.app))


def _ftrace(events: str) -> str:
    return (
        'data_sources { config { name: "linux.ftrace" '
        f"ftrace_config {{ {events} }} }} }}"
    )


def _java_heap(app: str) -> str:
    return (
        'data_sources { config { name: "android.heapprofd" heapprofd_config { '
        f'sampling_interval_bytes: {_EVERY_ALLOCATION} process_cmdline: "{app}" '
        'heaps: "com.android.art" shmem_size_bytes: 16777216 block_client: true '
        f"continuous_dump_config {{ dump_interval_ms: {_INTERVAL_MS} }} }} }} }}"
    )
