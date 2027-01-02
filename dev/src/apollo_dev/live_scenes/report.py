from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.live_scenes import domain

if TYPE_CHECKING:
    from collections.abc import Mapping, Sequence


def scene_list(chapters: Sequence[domain.Chapter]) -> str:
    lines: list[str] = []
    for chapter in chapters:
        lines.append(chapter.title)
        for scene in chapter.scenes:
            lines.append(f"  {scene.name}{_where(scene)}")
            lines += [f"    - {expected}" for expected in scene.expects]
            if isinstance(scene, domain.OpenScene):
                lines.append(f"    Not scripted. {scene.reason}")
            elif isinstance(scene, domain.AndroidScene):
                reason = scene.not_on_mac or chapter.not_on_mac
                lines.append(f"    Not on the Mac. {reason}")
    return "\n".join(lines)


def _where(scene: domain.AnyScene) -> str:
    if isinstance(scene, domain.SharedScene):
        return " (also on the Mac)"
    return " (only on the Mac)" if isinstance(scene, domain.MacScene) else ""


def table(
    chapters: Sequence[domain.Chapter], results: Mapping[str, domain.Result]
) -> str:
    lines = ["# Live scenes", "", _summary(results), ""]
    for chapter in chapters:
        rows = [
            _row(scene, results[scene.name])
            for scene in chapter.scenes
            if scene.name in results
        ]
        if rows:
            lines += [
                f"## {chapter.title}",
                "",
                "| Scene | What must be seen | Result | Pictures |",
                "| --- | --- | --- | --- |",
                *rows,
                "",
            ]
    return "\n".join(lines)


def _summary(results: Mapping[str, domain.Result]) -> str:
    outcomes = [result.outcome for result in results.values()]
    return (
        f"{outcomes.count('passed')} passed, {outcomes.count('failed')} failed, "
        f"{outcomes.count('not scripted')} not scripted"
    )


def _row(scene: domain.AnyScene, result: domain.Result) -> str:
    outcome = f"{result.outcome}: {result.reason}" if result.reason else result.outcome
    if result.outcome != "not scripted":
        outcome += f" ({result.seconds:.0f} s, load {result.load:.0f})"
    pictures = " ".join(f"[{picture}]({picture})" for picture in result.pictures)
    cells = (scene.name, "<br>".join(scene.expects), outcome, pictures)
    return (
        "| "
        + " | ".join(cell.replace("|", "\\|").replace("\n", " ") for cell in cells)
        + " |"
    )
