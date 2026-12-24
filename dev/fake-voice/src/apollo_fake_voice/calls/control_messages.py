from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_fake_voice import json_fields
from apollo_fake_voice.calls import desk, scripts

if TYPE_CHECKING:
    from collections.abc import Callable, Iterable

    from apollo_fake_voice.json_fields import JsonObject

_SCRIPT_FIELDS = {
    "steps",
    "hears",
    "results",
    "commentary",
    "refuse",
    "interruptible",
    "repeat",
}


def parse_scripts(payload: JsonObject) -> tuple[scripts.Script, ...]:
    json_fields.reject_unknown_fields(payload, {"scripts"})
    return tuple(
        _parse_script(json_fields.as_object(item, "scripts"))
        for item in json_fields.as_list(payload.get("scripts"), "scripts")
    )


def _parse_script(source: JsonObject) -> scripts.Script:
    json_fields.reject_unknown_fields(source, _SCRIPT_FIELDS)
    if "steps" in source and "hears" in source:
        msg = "A script has either 'steps' or 'hears'."
        raise json_fields.InvalidPayloadError(msg)
    has_own_conversation = "steps" in source or "hears" in source
    refusal = source.get("refuse")
    try:
        return scripts.Script(
            steps=_parse_conversation(source),
            results=_parse_reactions(source, "results"),
            commentary=_parse_reactions(source, "commentary"),
            refusal=None
            if refusal is None
            else _parse_kind(refusal, "refuse", _REFUSALS, tag="as"),
            interruptible=json_fields.read_flag(source, "interruptible", default=True),
            repeat=json_fields.read_flag(
                source, "repeat", default=not has_own_conversation
            ),
        )
    except json_fields.InvalidPayloadError:
        raise
    except ValueError as error:
        raise json_fields.InvalidPayloadError(str(error)) from error


def _parse_conversation(source: JsonObject) -> tuple[scripts.Step, ...]:
    if "steps" in source:
        raw_steps = json_fields.as_list(source["steps"], "steps")
        return tuple(_parse_kind(item, "steps", _STEPS) for item in raw_steps)
    heard = json_fields.read_texts(source, "hears") or (scripts.DEFAULT_HEARD,)
    return tuple(step for text in heard for step in scripts.conversation_about(text))


def _parse_reactions(source: JsonObject, name: str) -> tuple[scripts.Reaction, ...]:
    raw_reactions = json_fields.as_list(source.get(name, []), name)
    return tuple(_parse_kind(item, name, _REACTIONS) for item in raw_reactions)


def _parse_kind[T](
    raw: object,
    name: str,
    kinds: dict[str, tuple[set[str], Callable[[JsonObject], T]]],
    *,
    tag: str = "do",
) -> T:
    source = json_fields.as_object(raw, name)
    kind = json_fields.read_text(source, tag)
    if kind not in kinds:
        msg = f"Unknown {tag!r} value {kind!r} in {name!r}. Use one of {sorted(kinds)}."
        raise json_fields.InvalidPayloadError(msg)
    fields, build = kinds[kind]
    json_fields.reject_unknown_fields(source, {tag, *fields})
    return build(source)


def _parse_wait(source: JsonObject) -> scripts.Wait:
    seconds = source.get("seconds")
    if isinstance(seconds, bool) or not isinstance(seconds, int | float) or seconds < 0:
        msg = "'seconds' must be a number of at least 0."
        raise json_fields.InvalidPayloadError(msg)
    return scripts.Wait(float(seconds))


def _parse_transcribe(source: JsonObject) -> scripts.Transcribe:
    return scripts.Transcribe(
        json_fields.read_text(source, "text"),
        wait=json_fields.read_flag(source, "wait", default=True),
    )


def _parse_hand_over(source: JsonObject) -> scripts.HandOver:
    say = source.get("say", scripts.DEFAULT_ACKNOWLEDGEMENT)
    return scripts.HandOver(
        requests=json_fields.read_texts(source, "requests"),
        say="" if say is None else json_fields.as_text(say, "say"),
    )


def _parse_say(source: JsonObject) -> scripts.Say:
    return scripts.Say(
        json_fields.read_text(source, "text"),
        over_user=json_fields.read_flag(source, "over_user", default=False),
        wait=json_fields.read_flag(source, "wait", default=True),
    )


def _parse_end(source: JsonObject) -> scripts.End:
    reason = json_fields.read_optional_text(source, "reason")
    return scripts.End() if reason is None else scripts.End(reason)


def _parse_speak(source: JsonObject) -> scripts.Speak:
    return scripts.Speak(json_fields.read_optional_text(source, "say") or "")


def _parse_cut_off(source: JsonObject) -> scripts.CutOff:
    return scripts.CutOff(
        after_words=json_fields.read_whole_number(
            source, "after_words", scripts.DEFAULT_CUT_AFTER_WORDS, low=1
        ),
        user_says=json_fields.read_optional_text(source, "user_says")
        or scripts.DEFAULT_INTERRUPTION,
    )


def _parse_talk_over(source: JsonObject) -> scripts.TalkOver:
    return scripts.TalkOver(json_fields.read_text(source, "user_says"))


def _parse_used_up(source: JsonObject) -> scripts.UsedUp:
    return scripts.UsedUp(
        resets_at=json_fields.read_optional_whole_number(source, "resets_at"),
        voice_limit_message=json_fields.read_optional_text(
            source, "voice_limit_message"
        ),
    )


_STEPS: dict[str, tuple[set[str], Callable[[JsonObject], scripts.Step]]] = {
    "wait_for_speech": (set(), lambda _: scripts.WaitForSpeech()),
    "wait_for_silence": (set(), lambda _: scripts.WaitForSilence()),
    "wait_for_result": (set(), lambda _: scripts.WaitForResult()),
    "wait": ({"seconds"}, _parse_wait),
    "transcribe": ({"text", "wait"}, _parse_transcribe),
    "hand_over": ({"requests", "say"}, _parse_hand_over),
    "say": ({"text", "over_user", "wait"}, _parse_say),
    "end": ({"reason"}, _parse_end),
    "drop": (set(), lambda _: scripts.Drop()),
}

_REACTIONS: dict[str, tuple[set[str], Callable[[JsonObject], scripts.Reaction]]] = {
    "speak": ({"say"}, _parse_speak),
    "ignore": (set(), lambda _: scripts.Ignore()),
    "cut_off": ({"after_words", "user_says"}, _parse_cut_off),
    "talk_over": ({"user_says"}, _parse_talk_over),
}

_REFUSALS: dict[str, tuple[set[str], Callable[[JsonObject], scripts.Refusal]]] = {
    "used_up": ({"resets_at", "voice_limit_message"}, _parse_used_up),
    "not_signed_in": (set(), lambda _: scripts.NotSignedIn()),
}


def parse_allowance(payload: JsonObject) -> desk.Allowance:
    json_fields.reject_unknown_fields(payload, {"used_percent", "resets_at"})
    return desk.Allowance(
        used_percent=json_fields.read_whole_number(payload, "used_percent", 0, low=0),
        resets_at=json_fields.read_optional_whole_number(payload, "resets_at"),
    )


def format_calls(calls: Iterable[desk.Call]) -> dict[str, object]:
    return {"calls": [_format_call(call) for call in calls]}


def _format_call(call: desk.Call) -> dict[str, object]:
    return {
        "id": call.id,
        "state": call.state,
        "ended_by": call.ended_by,
        "headers": dict(call.offer.headers),
        "session": call.offer.session,
        "audio": {
            "seconds": round(call.heard.seconds, 2),
            "speech_seconds": round(call.heard.speech_seconds, 2),
            "loudest_level": round(call.heard.loudest_level, 4),
        },
        "received": _format_log(call.received),
        "sent": _format_log(call.sent),
    }


def _format_log(log: Iterable[desk.LoggedMessage]) -> list[dict[str, object]]:
    return [{"at": entry.at, "message": entry.message} for entry in log]
