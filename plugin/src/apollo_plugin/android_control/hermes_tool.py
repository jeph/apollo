from __future__ import annotations

import abc
import dataclasses
from typing import TYPE_CHECKING, Annotated, Protocol, TypeAlias

import pydantic

from apollo_plugin.android_control import domain, tool_result
from apollo_plugin.shared import hermes_tool, session_requests

if TYPE_CHECKING:
    import concurrent.futures
    import enum

_OUTSIDE_APOLLO = "the user's mobile device can only be controlled from an Apollo chat."
_INTERRUPTED = "the user interrupted you before the device was asked."
_PICTURE_PIXELS = "Pixels in the last picture."
_UNCHANGED_PERCENT = 100


def _options(choices: type[enum.StrEnum]) -> pydantic.WithJsonSchema:
    return pydantic.WithJsonSchema(
        {"type": "string", "enum": [choice.value for choice in choices]}
    )


_Element: TypeAlias = Annotated[
    int, pydantic.Field(ge=1, description="Number from the latest list.")
]
_Pixel: TypeAlias = Annotated[int, pydantic.Field(ge=0)]
_Name: TypeAlias = Annotated[
    str, pydantic.StringConstraints(strip_whitespace=True, min_length=1)
]
_Gesture: TypeAlias = Annotated[domain.TapGesture, _options(domain.TapGesture)]
_Direction: TypeAlias = Annotated[
    domain.ScrollDirection, _options(domain.ScrollDirection)
]
_Key: TypeAlias = Annotated[domain.AndroidKey, _options(domain.AndroidKey)]


class ActionArguments(hermes_tool.Arguments, abc.ABC):
    @abc.abstractmethod
    def to_action(self) -> domain.Action: ...


class _OpenApp(ActionArguments):
    app: _Name | None = pydantic.Field(
        default=None, description="Name as shown on the device."
    )
    link: _Name | None = pydantic.Field(
        default=None, description="https, http, geo, tel, sms, smsto or mailto."
    )

    def to_action(self) -> domain.Action:
        if self.app is not None and self.link is None:
            return domain.OpenApp(self.app)
        if self.link is not None and self.app is None:
            return domain.OpenLink(self.link)
        problem = "give exactly one of app or link"
        raise hermes_tool.ArgumentsError(problem)


class _Tap(ActionArguments):
    element: _Element | None = None
    x: _Pixel | None = pydantic.Field(default=None, description=_PICTURE_PIXELS)
    y: _Pixel | None = pydantic.Field(default=None, description=_PICTURE_PIXELS)
    gesture: _Gesture = domain.TapGesture.TAP

    def to_action(self) -> domain.Action:
        match self.element, self.x, self.y:
            case int(element), None, None:
                return domain.TapElement(element, self.gesture)
            case None, int(x), int(y):
                return domain.TapPoint(domain.PicturePoint(x, y), self.gesture)
        problem = "give either element, or both x and y"
        raise hermes_tool.ArgumentsError(problem)


class _Type(ActionArguments):
    text: str
    element: _Element | None = pydantic.Field(
        default=None,
        description=(
            "Field to type in, as a number from the latest list. Default: the "
            "focused one."
        ),
    )
    replace: bool = pydantic.Field(
        default=False, description="Replace what the field contains."
    )
    submit: bool = pydantic.Field(default=False, description="Press enter afterwards.")

    def to_action(self) -> domain.Action:
        if not self.text and not self.replace and not self.submit:
            problem = "text is empty, so there is nothing to type"
            raise hermes_tool.ArgumentsError(problem)
        return domain.TypeText(
            text=self.text,
            element=self.element,
            replace=self.replace,
            submit=self.submit,
        )


class _Scroll(ActionArguments):
    direction: _Direction = pydantic.Field(description="Where to reveal more content.")
    element: _Element | None = pydantic.Field(
        default=None,
        description=(
            "What to scroll, if several things can, as a number from the latest list."
        ),
    )

    def to_action(self) -> domain.Action:
        return domain.Scroll(self.direction, self.element)


class _Swipe(ActionArguments):
    from_x: _Pixel
    from_y: _Pixel
    to_x: _Pixel
    to_y: _Pixel
    hold: bool = pydantic.Field(
        default=False, description="Press and hold first, to drag."
    )

    def to_action(self) -> domain.Action:
        return domain.Swipe(
            start=domain.PicturePoint(self.from_x, self.from_y),
            end=domain.PicturePoint(self.to_x, self.to_y),
            hold=self.hold,
        )


class _Pinch(ActionArguments):
    scale: float = pydantic.Field(
        default=1,
        ge=0.25,
        le=4,
        description="2 zooms in to twice the size, 0.5 zooms out to half.",
    )
    rotation: int = pydantic.Field(
        default=0,
        ge=-180,
        le=180,
        description="Degrees clockwise. Not every app can rotate.",
    )
    element: _Element | None = pydantic.Field(
        default=None,
        description=(
            "What to pinch, as a number from the latest list. Default: the middle of "
            "the screen."
        ),
    )
    x: _Pixel | None = pydantic.Field(default=None, description=_PICTURE_PIXELS)
    y: _Pixel | None = pydantic.Field(default=None, description=_PICTURE_PIXELS)

    def to_action(self) -> domain.Action:
        scale_percent = round(self.scale * 100)
        if scale_percent == _UNCHANGED_PERCENT and not self.rotation:
            problem = "give a scale other than 1, a rotation, or both"
            raise hermes_tool.ArgumentsError(problem)
        match self.element, self.x, self.y:
            case int() | None, None, None:
                point = None
            case None, int(x), int(y):
                point = domain.PicturePoint(x, y)
            case _:
                problem = "give either element, or both x and y, or none of them"
                raise hermes_tool.ArgumentsError(problem)
        return domain.Pinch(
            element=self.element,
            point=point,
            scale_percent=scale_percent,
            rotation=self.rotation,
        )


class _PressKey(ActionArguments):
    key: _Key

    def to_action(self) -> domain.Action:
        return domain.PressKey(self.key)


class _PerformAction(ActionArguments):
    element: _Element
    action: str = pydantic.Field(min_length=1, description="Exactly as listed.")
    value: str | None = pydantic.Field(
        default=None, description="If the action needs one, such as a slider's value."
    )

    def to_action(self) -> domain.Action:
        return domain.Perform(self.element, self.action, self.value)


@dataclasses.dataclass(frozen=True)
class Definition:
    name: str
    schema: dict[str, object]
    arguments: type[ActionArguments]


def _define(
    tool: tool_result.MobileTool, description: str, arguments: type[ActionArguments]
) -> Definition:
    return Definition(
        name=tool.value,
        schema=hermes_tool.tool_schema(tool.value, description, arguments),
        arguments=arguments,
    )


DEFINITIONS = (
    _define(
        tool_result.MobileTool.OPEN_APP,
        "Open an app or a link on the user's mobile device. Give exactly one of them. "
        "A tel link opens the dialer without calling.",
        _OpenApp,
    ),
    _define(
        tool_result.MobileTool.TAP,
        "Tap something on the user's mobile screen. Give element, or x and y for "
        "something that is not listed.",
        _Tap,
    ),
    _define(
        tool_result.MobileTool.TYPE,
        "Type text into a field on the user's mobile device.",
        _Type,
    ),
    _define(
        tool_result.MobileTool.SCROLL,
        "Scroll the user's mobile screen.",
        _Scroll,
    ),
    _define(
        tool_result.MobileTool.SWIPE,
        "Swipe or drag between two points on the user's mobile screen. Points are "
        "pixels in the last picture.",
        _Swipe,
    ),
    _define(
        tool_result.MobileTool.PINCH,
        "Zoom or rotate with two fingers on the user's mobile screen, such as in a map "
        "or a photo. Give scale, rotation or both. Apps may zoom more or less than "
        "asked, so look at the result.",
        _Pinch,
    ),
    _define(
        tool_result.MobileTool.PRESS_KEY,
        "Go back or home, or press another system key on the user's mobile device.",
        _PressKey,
    ),
    _define(
        tool_result.MobileTool.PERFORM_ACTION,
        "Do one of the actions listed for an element on the user's mobile screen.",
        _PerformAction,
    ),
)


class AndroidHost(Protocol):
    def control_android(
        self,
        conversation_id: str,
        action: domain.Action,
        permit: session_requests.SendPermit,
    ) -> concurrent.futures.Future[domain.Report] | None: ...


class AndroidControlTools:
    def __init__(self, turn: hermes_tool.HermesTurn) -> None:
        self._turn = turn
        self._host: AndroidHost | None = None

    def attach(self, _native: object, host: AndroidHost) -> None:
        self._host = host

    def handle(self, arguments: type[ActionArguments], args: object) -> str:
        try:
            action = arguments.parse(args).to_action()
        except hermes_tool.ArgumentsError as exc:
            return tool_result.not_sent(f"{exc}. Correct the arguments and try again.")
        conversation_id = self._turn.apollo_conversation()
        if conversation_id is None:
            return tool_result.not_sent(_OUTSIDE_APOLLO)
        if self._turn.is_interrupted():
            return tool_result.not_sent(_INTERRUPTED)
        permit = session_requests.SendPermit()
        pending = (
            self._host.control_android(conversation_id, action, permit)
            if self._host is not None
            else None
        )
        if pending is None:
            return tool_result.for_model(
                domain.Report(error=domain.AndroidControlError.UNAVAILABLE)
            )
        report = self._turn.wait(pending)
        if report is not None:
            return tool_result.for_model(report)
        return (
            tool_result.not_sent(_INTERRUPTED)
            if permit.revoke()
            else tool_result.interrupted_by_user()
        )
