from __future__ import annotations

import collections
import itertools
import json
import pathlib
import sys
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from collections.abc import Iterable, Iterator, Sequence

type Json = dict[str, Any]
type Traits = collections.Counter[str]

_CHOICES = ("key", "button", "color", "tool")


def entries_of(path: pathlib.Path) -> list[Json]:
    entries: list[Json] = json.loads(path.read_text())
    return entries


def is_whole(entries: Sequence[Json]) -> bool:
    return _name(entries[0]) == "session.created"


def traits_of(entries: Sequence[Json]) -> Traits:
    traits: Traits = collections.Counter()
    for entry in entries:
        traits.update(_message_traits(entry))
    traits.update(
        f"{_name(before)}, then {_name(after)}"
        for before, after in itertools.pairwise(entries)
    )
    traits.update(_unanswered_traits(entries))
    traits.update(_batch_order_traits(entries))
    traits.update(_text_traits(entries))
    if is_whole(entries):
        traits.update(_session_traits(entries))
    return traits


def survey(folder: pathlib.Path) -> dict[str, Json]:
    sessions: Traits = collections.Counter()
    times: Traits = collections.Counter()
    for path in sorted(folder.glob("*.json")):
        found = traits_of(entries_of(path))
        sessions.update(found.keys())
        times.update(found)
    return {
        trait: {"sessions": sessions[trait], "times": times[trait]}
        for trait in sorted(times)
    }


def updates_of(entries: Iterable[Json]) -> Iterator[Json]:
    for entry in entries:
        if _name(entry) == "computer.commands":
            yield from entry["data"]["updates"]


def _name(entry: Json) -> str:
    data = entry["data"]
    return str(data["type"] if isinstance(data, dict) else entry["kind"])


def _fields(value: object) -> str:
    if isinstance(value, dict):
        inner = (f"{name} {_fields(item)}" for name, item in sorted(value.items()))
        return f"{{{', '.join(inner)}}}"
    if isinstance(value, list):
        kinds = sorted({_fields(item) for item in value})
        return f"[{' | '.join(kinds)}]"
    return type(value).__name__


def _without(source: Json, name: str) -> Json:
    return {key: value for key, value in source.items() if key != name}


def _message_traits(entry: Json) -> Iterator[str]:
    data = entry["data"]
    name = _name(entry)
    yield f"{entry['kind']}: {name}"
    if not isinstance(data, dict):
        return
    if 0 in _picture_times(data):
        yield f"{name} without the time of a picture"
    match data:
        case {"updates": updates}:
            yield f"{name}: {_fields(_without(data, 'updates'))}"
            yield _batch(updates)
            for update in updates:
                yield from _update_traits(update)
        case {"results": results, "held_modifiers": held}:
            yield f"{name}: {_fields(_without(data, 'results'))}"
            yield f"held keys: {held}"
            for result in results:
                yield from _result_traits(result)
        case {"arguments": arguments, "name": tool}:
            yield f"{name}: {_fields(_without(data, 'arguments'))}"
            yield from _tool_traits(tool, arguments)
        case _:
            yield f"{name}: {_fields(data)}"
            yield from _value_traits(name, data)


def _value_traits(name: str, data: Json) -> Iterator[str]:
    match data:
        case {"session": {"computer": computer, "tools": tools}}:
            yield f"computer: {json.dumps(computer, sort_keys=True)}"
            yield f"tools: {', '.join(tools) or 'none'}"
        case {"output": output, "status": status}:
            yield f"tool {status}: {_output(output)}"
        case {"delivery": value} | {"source": value} | {"outcome": value}:
            yield f"{name}: {value}"


def _result_traits(result: Json) -> Iterator[str]:
    code = result.get("code", "no code")
    yield f"command {result['status']}, {code}: {_fields(result)}"


def _tool_traits(name: str, arguments: Json) -> Iterator[str]:
    yield f"tool {name}: {_fields(arguments)}"
    if "key" in arguments:
        yield f"tool {name}: key={arguments['key']}"


def _picture_times(data: Json) -> list[object]:
    return [
        part["input_video_capture_ntp_ms"]
        for part in [data, *data.get("updates", [])]
        if "input_video_capture_ntp_ms" in part
    ]


def _batch(updates: Iterable[Json]) -> str:
    steps: list[str] = []
    for update in updates:
        is_ready = update["op"] == "ready"
        step = update["command"]["type"] if is_ready else update["op"]
        if step == "delta" and steps[-1:] == ["delta"]:
            continue
        steps.append(step)
    return f"batch: {', '.join(steps)}"


def _update_traits(update: Json) -> Iterator[str]:
    match update["op"]:
        case "ready":
            command = update["command"]
            yield f"ready: {_fields(_without(update, 'command'))}"
            yield from _command_traits(command["type"], command)
        case "delta":
            yield f"delta: {_fields(update)} of {update['field']}"
        case operation:
            yield f"{operation} {update['command_type']}: {_fields(update)}"


def _command_traits(name: str, command: Json) -> Iterator[str]:
    yield f"{name}: {_fields(command)}"
    for choice in _CHOICES:
        if choice in command:
            yield f"{name}: {choice}={command[choice]}"
    for distance in ("dx", "dy"):
        if distance in command:
            sign = (command[distance] > 0) - (command[distance] < 0)
            yield f"{name}: sign of {distance} is {sign}"
    if "character" in command:
        is_digit = command["character"].isdigit()
        yield f"{name}: {'digit' if is_digit else 'no digit'}"


def _output(output: str) -> str:
    return _fields(json.loads(output)) if output.startswith("{") else "text"


def _unanswered_traits(entries: Iterable[Json]) -> Iterator[str]:
    commands: set[str] = set()
    tools: set[str] = set()
    for entry in entries:
        data = entry["data"]
        match _name(entry):
            case "computer.commands" | "tool.call" as name:
                if commands:
                    yield f"{name} while earlier commands are unanswered"
                if tools:
                    yield f"{name} while a tool is at work"
                commands.update(
                    update["command_id"]
                    for update in data.get("updates", [])
                    if update["op"] == "ready"
                )
                if name == "tool.call":
                    tools.add(data["call_id"])
            case "computer.command.results":
                commands.difference_update(
                    result["command_id"] for result in data["results"]
                )
                if commands:
                    yield "results while later commands are unanswered"
            case "tool.result.submit":
                tools.discard(data["call_id"])


def _batch_order_traits(entries: Iterable[Json]) -> Iterator[str]:
    batches: list[list[str]] = []
    last: int | None = None
    for entry in entries:
        data = entry["data"]
        match _name(entry):
            case "computer.commands":
                number = int(data["batch_seq"])
                if last is not None:
                    yield f"batch_seq grows by {number - last}"
                last = number
                ready = [
                    update["command_id"]
                    for update in data["updates"]
                    if update["op"] == "ready"
                ]
                if ready:
                    batches.append(ready)
            case "computer.command.results":
                answered = [result["command_id"] for result in data["results"]]
                is_next = answered == (batches.pop(0) if batches else [])
                yield f"results {'match' if is_next else 'differ from'} the next batch"


def _text_traits(entries: Iterable[Json]) -> Iterator[str]:
    pieces: dict[str, str] = {}
    for update in updates_of(entries):
        command = update["command_id"]
        match update["op"]:
            case "begin":
                pieces[command] = update.get("preview", {}).get("text", "")
            case "delta" if update["field"] == "text":
                pieces[command] += update["append"]
            case "ready":
                kind = update["command"]["type"]
                if command not in pieces:
                    yield f"{kind} at once"
                elif pieces[command] == update["command"].get("text", ""):
                    yield f"{kind} in pieces that add up to the text"
                else:
                    yield f"{kind} in pieces that lack the end of the text"


def _session_traits(entries: Sequence[Json]) -> Iterator[str]:
    yield f"session ends after {_name(entries[-1])}"
    names = {_name(entry) for entry in entries}
    for name in ("computer.commands", "tool.call"):
        if name not in names:
            yield f"session without {name}"


if __name__ == "__main__":
    json.dump(survey(pathlib.Path(sys.argv[1])), sys.stdout, indent=2)
    sys.stdout.write("\n")
