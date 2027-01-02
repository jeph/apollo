from __future__ import annotations

import collections
import dataclasses
import itertools
from typing import TYPE_CHECKING, Protocol

from apollo_fake_voice.skydive import orders, scripts

if TYPE_CHECKING:
    from collections.abc import Iterator, Mapping, Sequence

    from apollo_fake_voice.calls import events

_UNKNOWN_PICTURE = 0
_SUCCEEDED = "succeeded"
_CLIENT_CLOSED = "client_closed"


@dataclasses.dataclass(frozen=True)
class SessionCreated:
    session_id: str
    session: Mapping[str, object]


@dataclasses.dataclass(frozen=True)
class InputAccepted:
    client_event_id: str


@dataclasses.dataclass(frozen=True)
class EventRejected:
    client_event_id: str | None


@dataclasses.dataclass(frozen=True)
class ResultRejected:
    client_event_id: str
    code: str
    message: str


@dataclasses.dataclass(frozen=True)
class Ordered:
    batch_seq: int
    updates: Sequence[orders.Update]


@dataclasses.dataclass(frozen=True)
class ToolCalled:
    call_id: str
    name: str
    arguments: Mapping[str, object]
    picture_ntp_ms: int


@dataclasses.dataclass(frozen=True)
class Scripted:
    message: Mapping[str, object]


@dataclasses.dataclass(frozen=True)
class Closed:
    reason: str
    client_event_id: str | None = None


type Event = (
    SessionCreated
    | InputAccepted
    | EventRejected
    | ResultRejected
    | Ordered
    | ToolCalled
    | Scripted
    | Closed
)


@dataclasses.dataclass(frozen=True)
class Input:
    event_id: str


@dataclasses.dataclass(frozen=True)
class CommandResults:
    event_id: str
    results: Sequence[orders.Result]


@dataclasses.dataclass(frozen=True)
class ToolResult:
    event_id: str
    result: orders.Result


@dataclasses.dataclass(frozen=True)
class Report:
    pass


@dataclasses.dataclass(frozen=True)
class Close:
    event_id: str


@dataclasses.dataclass(frozen=True)
class Invalid:
    event_id: str | None = None


type ClientEvent = Input | CommandResults | ToolResult | Close | Report | Invalid


class PictureTimes(Protocol):
    def taken_ntp_ms(self, seconds_ago: float) -> int | None: ...

    def has_one_from(self, at: float) -> bool: ...


@dataclasses.dataclass(frozen=True)
class _Late:
    due: float
    event: Event


class Conversation:
    def __init__(
        self,
        script: scripts.Script,
        ids: events.IdGenerator,
        pictures: PictureTimes,
        created: SessionCreated,
    ) -> None:
        self._ids = ids
        self._pictures = pictures
        self._waiting: collections.deque[Event] = collections.deque([created])
        self._late: list[_Late] = []
        self._batches = itertools.count(1)
        self._arrived: collections.Counter[type[scripts.Pause]] = collections.Counter()
        self._now = 0.0
        self._progress = self._perform(script.steps)
        self.commands: dict[str, orders.Task] = {}
        self.tools: dict[str, orders.Task] = {}
        self.ending: scripts.End | scripts.Drop | None = None

    def receive(self, event: ClientEvent) -> None:
        match event:
            case Input(event_id=event_id):
                self._arrived[scripts.WaitForInput] += 1
                self._waiting.append(InputAccepted(event_id))
            case CommandResults():
                self._take_command_results(event)
            case ToolResult():
                self._take_tool_result(event)
            case Close(event_id=event_id):
                self._progress = self._close(Closed(_CLIENT_CLOSED, event_id))
            case Invalid(event_id=event_id):
                self._waiting.append(EventRejected(event_id))

    def cue(self) -> None:
        self._arrived[scripts.WaitForCue] += 1

    def break_off(self, reason: str) -> None:
        self.ending = scripts.End(reason)

    def tick(self, now: float) -> Iterator[Event]:
        self._now = now
        next(self._progress, None)
        due = [late for late in self._late if late.due <= now]
        self._late = [late for late in self._late if late.due > now]
        self._waiting.extend(late.event for late in due)
        while self._waiting:
            yield self._waiting.popleft()

    def _take_command_results(self, event: CommandResults) -> None:
        results = {
            task.id: task.result
            for task in self.commands.values()
            if task.result is not None
        }
        for result in event.results:
            command = self.commands.get(result.id)
            if command is None:
                message = "Command was not issued."
                self._reject(event.event_id, "unknown_command", message)
                return
            if results.setdefault(result.id, result) != result:
                message = "Conflicting command result."
                self._reject(event.event_id, "invalid_result", message)
                return
            if command.is_confirmation and result.status == _SUCCEEDED:
                message = "Unexpected command result output."
                self._reject(event.event_id, "invalid_result", message)
                return
        for result in event.results:
            self.commands[result.id].result = result
        if any(result.status != _SUCCEEDED for result in event.results):
            self._waiting.append(InputAccepted(event.event_id))

    def _take_tool_result(self, event: ToolResult) -> None:
        tool = self.tools.get(event.result.id)
        if tool is None or tool.result is not None:
            message = "Tool call is not awaiting a result."
            self._reject(event.event_id, "unknown_call", message)
            return
        tool.result = event.result
        self._waiting.append(InputAccepted(event.event_id))

    def _reject(self, event_id: str, code: str, message: str) -> None:
        self._waiting.append(ResultRejected(event_id, code, message))

    def _perform(self, steps: Sequence[scripts.Step]) -> Iterator[None]:
        for step in steps:
            match step:
                case scripts.Order():
                    self._order(step)
                case scripts.CallTool():
                    self._call_tool(step)
                case scripts.Send(message=message):
                    self._waiting.append(Scripted(message))
                case scripts.End(reason=reason):
                    yield from self._close(Closed(reason))
                    return
                case scripts.Drop():
                    self.ending = step
                    return
                case _:
                    yield from self._wait_for(step)

    def _close(self, event: Closed) -> Iterator[None]:
        self._waiting.append(event)
        self.ending = scripts.End(event.reason)
        yield

    def _wait_for(self, step: scripts.Pause) -> Iterator[None]:
        since = self._now
        while not self._is_over(step, since):
            yield

    def _is_over(self, step: scripts.Pause, since: float) -> bool:
        match step:
            case scripts.WaitForPicture(after=after):
                return self._pictures.has_one_from(since + after)
            case scripts.WaitForResults():
                return not self._is_result_missing()
            case scripts.Wait(seconds=seconds):
                return self._now >= since + seconds
            case _:
                has_arrived = self._arrived[type(step)] > 0
                self._arrived[type(step)] -= has_arrived
                return has_arrived

    def _is_result_missing(self) -> bool:
        # Nobody tells Skydive that a confirmed click was done.
        commands = (task for task in self.commands.values() if not task.is_confirmation)
        return any(
            task.result is None
            for task in itertools.chain(commands, self.tools.values())
        )

    def _order(self, step: scripts.Order) -> None:
        tasks = [
            orders.Task(self._ids.next_id("cmd"), command) for command in step.commands
        ]
        self.commands.update({task.id: task for task in tasks})
        split = orders.in_pieces if step.in_pieces else orders.whole
        for updates in split(tasks, self._picture_ntp_ms(step)):
            self._say(step, Ordered(next(self._batches), updates))

    def _call_tool(self, step: scripts.CallTool) -> None:
        call_id = self._ids.next_id("call")
        what = {"name": step.name, "arguments": step.arguments}
        self.tools[call_id] = orders.Task(call_id, what)
        picture_ntp_ms = self._picture_ntp_ms(step)
        self._say(step, ToolCalled(call_id, step.name, step.arguments, picture_ntp_ms))

    def _picture_ntp_ms(self, decision: scripts.Decision) -> int:
        if decision.seen_ago is None:
            return _UNKNOWN_PICTURE
        return self._pictures.taken_ntp_ms(decision.seen_ago) or _UNKNOWN_PICTURE

    def _say(self, decision: scripts.Decision, event: Event) -> None:
        if decision.delay:
            self._late.append(_Late(self._now + decision.delay, event))
        else:
            self._waiting.append(event)
