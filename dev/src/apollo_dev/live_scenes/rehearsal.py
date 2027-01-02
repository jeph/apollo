from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING

from apollo_dev.device import domain as device_domain
from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.live_scenes import domain, shared_stage
from apollo_dev.mac import domain as mac_domain
from apollo_dev.skydive import domain as skydive_domain
from apollo_dev.stack import domain as stack_domain
from apollo_dev.voice import domain as voice_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Sequence

_FAILURES = (
    domain.SceneFailedError,
    device_domain.DeviceError,
    fakes_domain.SchemaError,
    fakes_domain.TransportError,
    mac_domain.MacError,
    skydive_domain.UnknownSessionError,
    stack_domain.CommandFailedError,
    voice_domain.UnknownCallError,
)


@dataclasses.dataclass(frozen=True)
class Rehearsal[S: shared_stage.SharedStage]:
    """Plays scenes one after the other, each from a freshly started app."""

    build_stage: Callable[[str], S]
    clock: device_domain.Clock
    read_load: Callable[[], float]
    folder: pathlib.Path
    on_result: Callable[[domain.Result], None]

    def play(self, scenes: Sequence[domain.Scene[S] | domain.OpenScene]) -> None:
        try:
            for scene in scenes:
                if isinstance(scene, domain.Scene):
                    self.on_result(self._play(scene))
                else:
                    result = domain.Result(scene.name, "not scripted", scene.reason)
                    self.on_result(result)
        finally:
            self.build_stage("end").tidy_up()

    def _play(self, scene: domain.Scene[S]) -> domain.Result:
        self._forget_earlier_run(scene.name)
        started = self.clock.now()
        played = self.build_stage(scene.name)
        outcome: domain.Outcome = "passed"
        reason = ""
        try:
            played.prepare()
            scene.play(played)
        except _FAILURES as error:
            outcome, reason = "failed", str(error).splitlines()[0]
            self._keep_evidence(played, scene.name)
        return domain.Result(
            scene.name,
            outcome,
            reason,
            round(self.clock.now() - started, 1),
            round(self.read_load(), 1),
            tuple(played.pictures),
        )

    def _forget_earlier_run(self, name: str) -> None:
        for path in self.folder.glob(f"{name}-[0-9]*.png"):
            path.unlink()
        (self.folder / f"{name}.txt").unlink(missing_ok=True)

    def _keep_evidence(self, played: S, name: str) -> None:
        lines: list[str] = []
        try:
            played.shoot("failed")
            lines += played.describe_page()
            lines.append(played.describe_screen())
            lines += played.describe_call()
        except _FAILURES as error:
            lines.append(str(error))
        (self.folder / f"{name}.txt").write_text("\n".join(lines) + "\n")
