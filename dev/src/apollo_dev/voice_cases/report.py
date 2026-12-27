from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.voice_cases import domain

if TYPE_CHECKING:
    from collections.abc import Mapping, Sequence


def transcript(
    case: domain.Case, recording: domain.Recording, verdict: domain.Verdict
) -> str:
    lines = [
        f"{entry.at:7.2f}  {line}"
        for entry in recording.entries
        if (line := _line(case, entry)) is not None
    ]
    return "\n".join([case.about, *lines, verdict.result, *verdict.reasons, ""])


def table(verdicts: Mapping[tuple[str, int], domain.Verdict]) -> str:
    runs = sorted({run for _, run in verdicts})
    names = list(dict.fromkeys(name for name, _ in verdicts))
    width = max(map(len, names))
    rows = [f"{'case':{width}}  " + "  ".join(f"{run:<6}" for run in runs) + "  passed"]
    for name in names:
        results = [
            verdicts[name, run].result if (name, run) in verdicts else ""
            for run in runs
        ]
        rows.append(
            f"{name:{width}}  "
            + "  ".join(f"{result:<6}" for result in results)
            + f"  {results.count('pass')} of {len(results) - results.count('')}"
        )
    return "\n".join(rows)


def seconds_used(recordings: Sequence[domain.Recording]) -> float:
    return sum(map(_seconds_used, recordings))


def _seconds_used(recording: domain.Recording) -> float:
    for entry in recording.entries:
        match entry.data:
            case {
                "type": "session.closed",
                "usage": {"audio_duration_ms": int(milliseconds)},
            }:
                return milliseconds / 1000
            case _:
                pass
    return 0.0


def _line(case: domain.Case, entry: domain.Entry) -> str | None:
    match entry.kind, entry.data:
        case "event", data:
            return _event_line(data)
        case "sent", {"channel": channel, "content": [{"text": text}, *_]}:
            return f"      app -> voice ({channel}): {text}"
        case "step", {"step": int(index)}:
            return f"   -- {_step_line(case.steps[index])}"
        case "stuck" | "problem" | "app", data if data.get("type") != "ready":
            return f"   -- {entry.kind}: {', '.join(map(str, data.values()))}"
        case _:
            return None


def _event_line(event: domain.Message) -> str | None:
    match event:
        case {"type": "turn.done", "turn": {"role": role, "transcript": text}}:
            speaker = "VOICE" if role == "assistant" else "USER"
            return f"{speaker:>5}: {str(text).strip()}"
        case {"type": "delegation.created", "item": {"content": [{"text": text}, *_]}}:
            return f"      voice -> Hermes: {text}"
        case {"type": "error", "error": error}:
            return f"   !! OpenAI: {error}"
        case {"type": "session.closed", "reason": reason}:
            return f"   -- ended: {reason}"
        case _:
            return None


def _step_line(step: domain.Step) -> str:
    match step:
        case domain.Say():
            return f"the user says: {step.text}"
        case domain.Type():
            return f"the user types: {step.text}"
        case domain.Deliver():
            return f"Hermes sends a {step.kind}"
        case domain.Note():
            return "Hermes makes progress"
        case domain.Screen():
            return f"the screen: {step.event} {step.picture or ''}"
        case domain.Wait() | domain.WaitFor():
            return "waiting"
