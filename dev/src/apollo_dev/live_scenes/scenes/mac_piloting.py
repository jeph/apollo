from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import (
    cockpit,
    domain,
    ink_pictures,
    orders,
    shared_stage,
)

if TYPE_CHECKING:
    from collections.abc import Callable

    from apollo_dev.live_scenes import mac_cockpit, mac_stage

_BUSY_MS = 9000
_BUSY_SECONDS = _BUSY_MS // 1000
_RESTED_MS = 700
_SLOW_DRAG_SECONDS = 2
_DRAG_STEPS = 5
_STROKE_MOVES = 16
_INKED_PIXELS = 300
_COMPOSER_HEIGHT = 80
_SHEET_SHARE = 0.02
_SAME_SHARE = 0.01
_MIDDLE_BUTTON = 1
_TEXT = "Zoë & the 2 yaks"
_HIDDEN_TEXT = "Made up 2?"
_LONG_ACTION = "send the message to everyone in the address book, " * 40
_BUSY = orders.order(orders.sleep(_BUSY_MS))
_TAKEN_OVER = "skipped user_input"
_OVERTAKEN = "skipped stale_context"
_DECLINED = ("confirm", "skipped review_cancelled")
_BLOCKED = "failed blocked"
_NOT_YET = "no result"
_TEXT_DONE = ("text", cockpit.DONE)
_GERMAN = "com.apple.keylayout.German"
_RUSSIAN = "com.apple.keylayout.Russian"


def _click(pilot: mac_cockpit.MacCockpit, name: str, **more: object) -> orders.Step:
    return orders.order(orders.move(pilot.spot(name)), orders.CLICK, **more)


def _hold_a_lot(pilot: mac_cockpit.MacCockpit, *after: orders.Command) -> orders.Step:
    """Let Skydive drag with a key down."""
    return orders.order(
        orders.hold("shift"),
        orders.move(pilot.spot("field", 0.2)),
        orders.GRAB,
        orders.move(pilot.spot("field", 0.6)),
        *after,
    )


_HELD_A_LOT = (
    ("hold", cockpit.DONE),
    cockpit.MOVED,
    ("drag", cockpit.DONE),
    cockpit.MOVED,
)


def _see_a_lot_held(play: mac_stage.MacStage, pilot: mac_cockpit.MacCockpit) -> None:
    pilot.wait_for_report("pressed", lambda it: it["on"] == "field")
    play.wait_until(
        "that the button and Shift are down",
        lambda: play.held_input() == ("left button", "shift"),
    )


def _wait_until_busy(play: mac_stage.MacStage, pilot: mac_cockpit.MacCockpit) -> None:
    play.wait_until("the orders", lambda: ("sleep", _NOT_YET) in pilot.results())


def _see_no_click_on_first(
    play: mac_stage.MacStage, pilot: mac_cockpit.MacCockpit
) -> None:
    clicks = [report["on"] for report in pilot.reports("click")]
    play.check(f"no click on the button, not {clicks}", passed="first" not in clicks)


def _see_quiet_end(play: mac_stage.MacStage, pilot: mac_cockpit.MacCockpit) -> None:
    pilot.see_it_over("client_left")
    play.see_microphone_free()
    play.must_not_see("Try again")


def _see_works_again(play: mac_stage.MacStage, pilot: mac_cockpit.MacCockpit) -> None:
    """Start another session on the same page."""
    before = len(play.skydive.sessions())
    pilot.start(_click(pilot, "second"))
    pilot.see_results(cockpit.MOVED, cockpit.CLICKED)
    pilot.see_clicks("second")
    sessions = len(play.skydive.sessions())
    play.check("one more session", passed=sessions == before + 1)
    pilot.stop()
    _see_quiet_end(play, pilot)


@domain.mac_scene(
    "mac-pilot-introduction",
    "Before the first time, the sheet says what Pilot sees and does",
    "Not now starts nothing",
    "Start Pilot turns him on, and the sheet closes",
)
def _for_the_first_time(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    play.set_introduced(value=False)
    play.restart_apollo()
    play.call_assistant()
    play.tap("Start Pilot")
    play.see("Let Pilot use this Mac")
    play.shoot("introduction")
    play.tap("Not now")
    play.must_not_see("Let Pilot use this Mac")
    play.check("no session after Not now", passed=not play.skydive.sessions())
    play.tap("Start Pilot")
    play.see("Let Pilot use this Mac")
    play.tap("Start Pilot")
    play.wait_until("that Pilot is on", pilot.is_on)
    play.must_not_see(shared_stage.BESIDE_FIELD)
    play.shoot("on")


@domain.mac_scene(
    "mac-pilot-no-control",
    "Without leave to use the Mac, the sheet says what Pilot needs",
    "No session starts",
)
def _without_control(play: mac_stage.MacStage) -> None:
    _start_without(play, "PostEvent", "Pilot needs control of your Mac")


@domain.mac_scene(
    "mac-pilot-no-screen",
    "Without leave to record the screen, the sheet says what Pilot needs",
    "No session starts",
)
def _without_the_screen(play: mac_stage.MacStage) -> None:
    _start_without(play, "ScreenCapture", "Pilot needs to see your screen")


def _start_without(
    play: mac_stage.MacStage, permission: domain.Permission, notice: str
) -> None:
    play.take_permission(permission)
    play.restart_apollo()
    play.call_assistant()
    play.tap("Start Pilot")
    play.see(notice)
    play.shoot("notice")
    play.check("no session", passed=not play.skydive.sessions())
    play.see_microphone_free()


@domain.mac_scene(
    "mac-pilot-at-once",
    "An order that comes before Pilot knows the time of his pictures is carried out",
    "Nothing happens on the screen before the banner is there",
)
def _at_once(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    play.watch_windows()
    pilot.start_with(
        _click(pilot, "first", seen_ago=None),
        orders.FIRST_PICTURE,
        _click(pilot, "second"),
    )
    pilot.see_results(cockpit.MOVED, cockpit.CLICKED, cockpit.MOVED, cockpit.CLICKED)
    pilot.see_clicks("first", "second")
    banner_at = play.shown_since(pilot.banner_frame())
    clicked_at = pilot.reports("pressed")[0]["at"]
    play.check(
        f"the banner before the first click, not {banner_at - clicked_at} ms after it",
        passed=banner_at < clicked_at,
    )


@domain.mac_scene(
    "mac-pilot-first-picture", "Skydive never sees the sheet, also not at the start"
)
def _without_the_sheet(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    corner, end = pilot.pixel("field", 0.05, 0.05), pilot.pixel("field", 0.9, 0.95)
    page = (corner.x, corner.y, end.x, end.y)
    before = play.take_picture("before")
    play.call_assistant()
    play.see("Start Pilot")
    play.pause(1)
    sheet = play.take_picture("sheet")
    hidden = ink_pictures.changed_share(before, sheet, page)
    play.check("a sheet over the page", passed=hidden > _SHEET_SHARE)
    play.press("escape")
    play.wait_until("that the sheet has closed", lambda: not play.sees("Start Pilot"))
    pilot.start_with()
    first = play.keep_picture("first", play.skydive.first_picture(pilot.session().id))
    changed = ink_pictures.changed_share(before, first, page)
    play.check(
        f"the page alone in the first picture, without {changed:.0%} of it",
        passed=changed < _SAME_SHARE,
    )


@domain.mac_scene(
    "mac-pilot-mouse",
    "Two quick clicks are a double click, and the middle button works",
    "A click with Command held is one for the page too",
)
def _clicking(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    there = orders.move(pilot.spot("first"))
    pilot.start(
        orders.order(there, orders.CLICK, orders.CLICK),
        orders.RESULTS,
        orders.order(orders.move(pilot.spot("second")), orders.MIDDLE_CLICK),
        orders.RESULTS,
        orders.order(orders.hold("cmd"), there, orders.CLICK, orders.RELEASE),
    )
    pilot.see_results(
        cockpit.MOVED,
        cockpit.CLICKED,
        cockpit.CLICKED,
        cockpit.MOVED,
        cockpit.CLICKED,
        ("hold", cockpit.DONE),
        cockpit.MOVED,
        cockpit.CLICKED,
        ("release", cockpit.DONE),
    )
    pilot.wait_for_report("double click", lambda it: it["on"] == "first")
    pilot.wait_for_report(
        "pressed",
        lambda it: it["on"] == "second" and it["button"] == _MIDDLE_BUTTON,
    )
    pilot.wait_for_report(
        "pressed", lambda it: it["on"] == "first" and it["held"] == ["Meta"]
    )
    play.see_nothing_held()


@domain.mac_scene(
    "mac-pilot-drag",
    "Pilot presses, moves step by step with the button down, and lets go at the end",
)
def _dragging(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    left, right = ("field", 0.2, 0.3), ("field", 0.8, 0.7)
    pilot.start(
        orders.order(
            orders.move(pilot.spot(*left)),
            orders.GRAB,
            orders.sleep(_RESTED_MS),
            orders.move(pilot.spot(*right)),
            orders.RELEASE,
        )
    )
    pilot.see_results(
        cockpit.MOVED,
        ("drag", cockpit.DONE),
        ("sleep", cockpit.DONE),
        cockpit.MOVED,
        ("release", cockpit.DONE),
    )
    drag = pilot.wait_for_drag(pilot.on_page(*left), pilot.on_page(*right))
    play.check(f"a rest first, not {drag['ms']} ms", passed=drag["ms"] >= _RESTED_MS)
    steps = len(pilot.wait_for_report("moved")["path"])
    play.check(f"a drag in steps, not {steps}", passed=steps >= _DRAG_STEPS)
    play.see_nothing_held()


@domain.mac_scene(
    "mac-pilot-stroke",
    "Many short moves that Skydive sends one by one, but all at once, are one stroke",
)
def _stroking(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    stops = [0.1 + 0.8 * stop / _STROKE_MOVES for stop in range(_STROKE_MOVES + 1)]
    places = [("field", stop, 0.45 + 0.1 * (at % 2)) for at, stop in enumerate(stops)]
    first, *middle, last = [orders.move(pilot.spot(*place)) for place in places]
    pilot.start(
        orders.order(first, orders.GRAB),
        *map(orders.order, middle),
        orders.order(last, orders.RELEASE),
    )
    moves = [cockpit.MOVED] * _STROKE_MOVES
    pilot.see_results(
        cockpit.MOVED, ("drag", cockpit.DONE), *moves, ("release", cockpit.DONE)
    )
    start, *turns, end = [pilot.on_page(*place) for place in places]
    pilot.wait_for_drag(start, end)
    path = pilot.wait_for_report("moved")["path"]
    play.check(
        f"a zigzag through {turns}, not {path}",
        passed=cockpit.follows_zigzag(path, turns),
    )
    buttons = [
        (event["what"], event["button"])
        for event in play.page.reports()
        if event["what"] in {"pressed", "let go"}
    ]
    play.check(
        f"one left-button stroke, not {buttons}",
        passed=buttons == [("pressed", 0), ("let go", 0)],
    )
    keys = [report["key"] for report in pilot.reports("key")]
    play.check(f"no key, not {keys}", passed=not keys)
    play.see_nothing_held()


@domain.mac_scene(
    "mac-pilot-scroll-back",
    "After the page moved up, a positive dy shows its beginning again",
    "Page Down and Home move it too",
)
def _scrolling_back(play: mac_stage.MacStage) -> None:
    there = 600
    pilot = play.pilot().open_page()
    pilot.start(
        orders.order(
            orders.move(pilot.spot("second", 1.2)), orders.CLICK, orders.scroll(-there)
        ),
        orders.CUE,
        orders.order(orders.scroll(there // 2)),
        orders.CUE,
        orders.order(orders.press("pagedown")),
        orders.CUE,
        orders.order(orders.press("home")),
    )
    wanted = pilot.page_pixels(there)
    slack = wanted / 10
    pilot.wait_for_report("scrolled", lambda it: abs(it["y"] - wanted) < slack)
    pilot.cue()
    pilot.wait_for_report("scrolled", lambda it: abs(it["y"] - wanted / 2) < slack)
    pilot.cue()
    pilot.wait_for_report("scrolled", lambda it: it["y"] > wanted + slack)
    pilot.cue()
    pilot.wait_for_report("scrolled", lambda it: it["y"] == 0)


@domain.mac_scene(
    "mac-pilot-keys",
    "Option with Backspace deletes a word, and Command with Left goes to the start",
)
def _pressing_keys(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(
        _click(pilot, "name"),
        orders.RESULTS,
        orders.order(orders.text("two three four")),
        orders.order(orders.hold("option"), orders.press("backspace"), orders.RELEASE),
        orders.order(orders.hold("cmd"), orders.press("left"), orders.RELEASE),
        orders.order(orders.text("one ")),
    )
    pilot.wait_for_report("typed", lambda it: it["text"] == "two three ")
    pilot.wait_for_report("typed", lambda it: it["text"] == "one two three ")
    play.see_nothing_held()


def _type_in_layout(play: mac_stage.MacStage, layout: str) -> None:
    pilot = play.pilot().open_page()
    play.choose_keyboard(layout)
    pilot.start(
        _click(pilot, "name"),
        orders.RESULTS,
        orders.order(orders.text(_TEXT)),
        orders.CUE,
        orders.order(orders.hold("cmd"), orders.letter("z"), orders.RELEASE),
        orders.CUE,
        orders.order(orders.text("old")),
        orders.order(orders.hold("cmd"), orders.letter("a"), orders.RELEASE),
        orders.order(orders.text("new 🎈")),
    )
    pilot.wait_for_report("typed", lambda it: it["text"] == _TEXT)
    play.shoot("typed")
    pilot.cue()
    pilot.wait_for_report("typed", lambda it: it["text"] == "")
    pilot.cue()
    pilot.wait_for_report("typed", lambda it: it["text"] == "new 🎈")
    play.see_nothing_held()


@domain.mac_scene(
    "mac-pilot-german-keyboard",
    "With Y and Z in each other's place, the text is right",
    "Command with Z takes it back, and Command with A selects everything",
)
def _typing_on_a_german_keyboard(play: mac_stage.MacStage) -> None:
    _type_in_layout(play, _GERMAN)


@domain.mac_scene(
    "mac-pilot-russian-keyboard",
    "With a keyboard that has no Latin letters, text and shortcuts are the same",
)
def _typing_on_a_russian_keyboard(play: mac_stage.MacStage) -> None:
    _type_in_layout(play, _RUSSIAN)


@domain.mac_scene(
    "mac-pilot-password",
    "Pilot types into a password field and then into the next one",
    "His own keys don't count as the user's there, although macOS hides who typed",
    "What the user types into a password field stops him",
)
def _in_a_password_field(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(
        _click(pilot, "secret"),
        orders.RESULTS,
        orders.order(orders.text(_HIDDEN_TEXT)),
        orders.RESULTS,
        _click(pilot, "name"),
        orders.RESULTS,
        orders.order(orders.text("Maria")),
        orders.RESULTS,
        _click(pilot, "secret"),
        orders.RESULTS,
        _BUSY,
        _click(pilot, "first"),
    )
    _wait_until_busy(play, pilot)
    pilot.wait_for_report("secret", lambda it: it["text"] == _HIDDEN_TEXT)
    pilot.wait_for_report("typed", lambda it: it["text"] == "Maria")
    play.pause(2)
    play.press("a")
    pilot.wait_for_report("secret", lambda it: len(it["text"]) == len(_HIDDEN_TEXT) + 1)
    pilot.see_results(
        cockpit.MOVED,
        cockpit.CLICKED,
        _TEXT_DONE,
        cockpit.MOVED,
        cockpit.CLICKED,
        _TEXT_DONE,
        cockpit.MOVED,
        cockpit.CLICKED,
        ("sleep", _TAKEN_OVER),
        ("move", _TAKEN_OVER),
        ("click", _TAKEN_OVER),
    )
    play.pause(_BUSY_SECONDS)
    pilot.see_clicks("secret", "name", "secret")


@domain.mac_scene(
    "mac-pilot-click-through-ink",
    "Ink lies over the button, and Skydive's click goes through it",
    "The ink stays until the user clicks",
)
def _clicking_through_ink(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    here = pilot.pixel("first")
    _click_through_ink(play, pilot)
    play.touch(pilot.point("first"))
    pilot.see_clicks("first", "first")
    play.pause(1)
    wiped = play.take_picture("wiped")
    play.check("no ink any more", passed=ink_pictures.red_pixels(wiped, here) == 0)


@domain.mac_scene(
    "mac-pilot-full-screen",
    "Above an app in full screen are the banner and the ink, and a click goes through",
    "Stop works there too",
)
def _in_full_screen(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    play.press("ctrl+cmd+f")
    play.pause(3)
    pilot.look_again()
    _click_through_ink(play, pilot)
    pilot.stop()
    _see_quiet_end(play, pilot)


def _click_through_ink(play: mac_stage.MacStage, pilot: mac_cockpit.MacCockpit) -> None:
    stroke = orders.stroke(
        pilot.spot("first", 0.1), pilot.spot("first", 0.9), color="red", size=8
    )
    pilot.start(orders.order(stroke), orders.RESULTS, _click(pilot, "first"))
    pilot.see_results(("ink", cockpit.DONE), cockpit.MOVED, cockpit.CLICKED)
    pilot.see_clicks("first")
    drawn = play.take_picture("drawn")
    red = ink_pictures.red_pixels(drawn, pilot.pixel("first"))
    play.check("ink over the button", passed=red > _INKED_PIXELS)
    play.check("the banner", passed=pilot.is_on())


@domain.mac_scene(
    "mac-pilot-banner",
    "The user can drag the banner away, but not over the edge, and Pilot goes on",
    "The display stays on as long as Pilot is on",
)
def _dragging_the_banner(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(orders.CUE, orders.PICTURE, _click(pilot, "first"))
    before = pilot.banner()
    width, height = play.screen_size()
    pilot.drag_banner(device_domain.Point(width - 1, height - 1))
    play.pause(1)
    play.shoot("dragged")
    after, stop = pilot.banner(), pilot.stop_button()
    play.check(
        f"a banner that moved from {before} and is all on the display, not {after}",
        passed=before.x < after.x < stop.x < width and before.y < after.y < height,
    )
    play.check("a display that stays on", passed=play.keeps_display_on())
    pilot.cue()
    pilot.see_results(cockpit.MOVED, cockpit.CLICKED)
    pilot.stop()
    _see_quiet_end(play, pilot)
    play.wait_until(
        "that the display may turn off", lambda: not play.keeps_display_on()
    )


@domain.mac_scene(
    "mac-pilot-tools",
    "open_link opens the page, and open_app opens TextEdit but not Apollo",
    "What Skydive types then is in TextEdit",
    "read_screen gets an answer. What it reads can't be tried in a VM",
)
def _using_tools(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(
        orders.calls("open_link", link=f"{play.page.url}/linked"),
        orders.RESULTS,
        orders.CUE,
        orders.calls("open_app", name="Apollo Dev"),
        orders.calls("open_app", name="No Such App"),
        orders.RESULTS,
        orders.calls("open_app", name="textedit"),
        orders.CUE,
        orders.order(orders.text(_TEXT), in_pieces=True),
        orders.calls("read_screen"),
    )
    pilot.wait_for_report("opened", lambda it: it["path"] == "/linked")
    pilot.cue()
    play.see_in_front("TextEdit")
    play.pause(2)
    pilot.cue()
    play.see_in_text_edit(_TEXT)
    play.shoot("text-edit")
    play.wait_until(
        "an answer of every tool",
        lambda: all(tool.status is not None for tool in pilot.session().tools),
    )
    *tools, _ = pilot.session().tools
    answers = [tool.status for tool in tools]
    play.check(
        f"only refusals for Apollo and the unknown app, not {answers}",
        passed=answers == [cockpit.DONE, "failed", "failed", cockpit.DONE],
    )
    refusal = tools[1].output
    play.check(
        f"a refusal to open Apollo, not {refusal!r}",
        passed=refusal == "Only the user may open Apollo.",
    )


@domain.mac_scene(
    "mac-pilot-apollo-in-front",
    "Skydive can't click or type in Apollo's own window, and hears that",
    "He may leave it for another app, and types there",
)
def _with_apollo_in_front(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    play.open_apollo()
    window = play.see_apollo()
    composer = device_domain.Point(
        round(window.left + window.width / 2),
        round(window.top + window.height - _COMPOSER_HEIGHT / 2),
    )
    play.go_home()
    pilot.start(
        orders.CUE,
        orders.order(orders.move(pilot.in_picture(composer)), orders.CLICK),
        orders.order(orders.text(_TEXT)),
        orders.order(orders.press("enter")),
        orders.RESULTS,
        orders.calls("open_app", name="TextEdit"),
        orders.CUE,
        orders.order(orders.text(_TEXT)),
    )
    play.open_apollo()
    play.see_apollo()
    play.touch(composer)
    play.pause(1)
    pilot.cue()
    play.see_in_front("TextEdit")
    blocked = (
        cockpit.MOVED,
        ("click", _BLOCKED),
        ("text", _BLOCKED),
        ("press", _BLOCKED),
    )
    pilot.see_results(*blocked)
    play.check("no new message", passed=not play.hermes_was_asked(_TEXT))
    play.shoot("left")
    play.pause(2)
    pilot.cue()
    pilot.see_results(*blocked, _TEXT_DONE)
    play.see_in_text_edit(_TEXT)


@domain.mac_scene(
    "mac-pilot-confirm-pointer-moves",
    "The card stays while the user moves the mouse, and waits for the answer",
    "After Do it now, Pilot clicks at the right place and not where the mouse is",
)
def _moving_while_asked(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.ask_first(600)
    play.shoot("asked")
    play.move_pointer(pilot.point("name"), pilot.point("field", 0.7))
    play.pause(2)
    play.check("the card still there", passed=pilot.asks())
    pilot.see_results(("confirm", _NOT_YET))
    pilot.answer(may_go_on=True)
    pilot.see_no_question()
    pilot.see_clicks("first")
    pilot.see_results(("confirm", _NOT_YET))


@domain.mac_scene(
    "mac-pilot-confirm-too-long",
    "A card that can't show all of the question has no Do it now",
    "No answer then means no, and nothing is clicked",
)
def _asked_too_much(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.ask_first(25, action=_LONG_ACTION)
    play.shoot("asked")
    play.see("Pilot won\u2019t do this, because not all of it fits here.")
    play.check("no Do it now", passed=not pilot.can_agree())
    pilot.see_results(_DECLINED)
    pilot.see_no_question()
    pilot.see_clicks()


@domain.mac_scene(
    "mac-pilot-confirm-unseen",
    "No answer to a card that something hides means no, and nothing is clicked",
)
def _asked_unseen(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    what = orders.confirm(pilot.spot("first"), 5, "send message")
    pilot.start(orders.CUE, orders.order(what))
    play.cover_screen()
    pilot.cue()
    pilot.see_results(_DECLINED)
    play.pause(5)
    pilot.see_clicks()


@domain.mac_scene(
    "mac-pilot-confirm-then-hidden",
    "The card was there, but something hid it before the time was up: that means no",
)
def _asked_and_then_unseen(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.ask_first(30)
    play.cover_screen()
    pilot.see_results(_DECLINED)
    play.pause(5)
    pilot.see_clicks()


@domain.mac_scene(
    "mac-pilot-outdated",
    "What Skydive decided before the user clicked is refused, as things may have moved",
    "A fresh click works",
)
def _outdated(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(
        orders.CUE,
        _click(pilot, "first", seen_ago=10),
        orders.RESULTS,
        orders.PICTURE,
        _click(pilot, "second"),
    )
    play.touch(pilot.point("field", 0.5, 0.2))
    pilot.cue()
    pilot.see_results(
        ("move", _TAKEN_OVER), ("click", _TAKEN_OVER), cockpit.MOVED, cockpit.CLICKED
    )
    pilot.see_clicks("field", "second")


@domain.mac_scene(
    "mac-pilot-user-while-dragging",
    "When the user moves the mouse in the middle of a drag, Pilot lets go of all",
    "He drops what he was about to do, and Skydive hears what was done",
    "The user's next click is an ordinary one",
)
def _taken_over_while_dragging(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(_hold_a_lot(pilot, orders.sleep(_BUSY_MS), orders.CLICK))
    _see_a_lot_held(play, pilot)
    play.move_pointer(pilot.point("field", 0.6), pilot.point("field", 0.8))
    pilot.see_results(*_HELD_A_LOT, ("sleep", _TAKEN_OVER), ("click", _TAKEN_OVER))
    play.see_nothing_held()
    play.touch(pilot.point("second"))
    pressed = pilot.wait_for_report("pressed", lambda it: it["on"] == "second")
    play.check(f"no key held, not {pressed['held']}", passed=not pressed["held"])
    play.pause(_BUSY_SECONDS)
    pilot.see_clicks("field", "second")


@domain.mac_scene(
    "mac-pilot-user-holds",
    "While the user holds the mouse button, even without moving, Pilot does nothing",
    "Skydive hears it, and his next order works once the button is up",
)
def _user_holding(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(
        orders.CUE,
        _click(pilot, "first"),
        orders.calls("open_app", name="TextEdit"),
        orders.CUE,
        orders.PICTURE,
        _click(pilot, "second"),
    )
    refused = (("move", _TAKEN_OVER), ("click", _TAKEN_OVER))

    def see_pilot_wait() -> None:
        pilot.wait_for_report("pressed", lambda it: it["on"] == "field")
        play.pause(_SLOW_DRAG_SECONDS + 1)
        pilot.cue()
        pilot.see_results(*refused)
        play.wait_until(
            "a refused tool",
            lambda: [tool.status for tool in pilot.session().tools] == ["failed"],
        )
        play.check("a button that is still down", passed=not pilot.reports("let go"))

    play.while_dragging(
        pilot.point("field", 0.2), pilot.point("field", 0.8), 15, see_pilot_wait
    )
    pilot.wait_for_report("let go")
    pilot.cue()
    pilot.see_results(*refused, cockpit.MOVED, cockpit.CLICKED)
    pilot.see_clicks("field", "second")
    play.check("no TextEdit in front", passed=not play.has_window_of("TextEdit"))


@domain.mac_scene(
    "mac-pilot-user-types",
    "A key of the user drops what Pilot was about to do, and reaches the page",
    "Skydive hears it, and Pilot goes on with the next order",
)
def _user_typing(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(
        _click(pilot, "name"),
        orders.RESULTS,
        _BUSY,
        _click(pilot, "first"),
        orders.CUE,
        orders.PICTURE,
        _click(pilot, "second"),
    )
    _wait_until_busy(play, pilot)
    play.press("x")
    dropped = (
        cockpit.MOVED,
        cockpit.CLICKED,
        ("sleep", _TAKEN_OVER),
        ("move", _TAKEN_OVER),
        ("click", _TAKEN_OVER),
    )
    pilot.see_results(*dropped)
    pilot.wait_for_report("typed", lambda it: it["text"] == "x")
    play.pause(_BUSY_SECONDS)
    pilot.cue()
    pilot.see_results(*dropped, cockpit.MOVED, cockpit.CLICKED)
    pilot.see_clicks("name", "second")


@domain.mac_scene(
    "mac-pilot-other-display",
    "Another size of the display drops what Pilot was doing and clears his ink",
    "Skydive hears why, and Pilot stays on",
    "What Skydive clicks by his next picture is clicked at the right place",
)
def _on_another_display(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    play.resize_screen()
    play.pause(2)
    play.fill_screen_with_page()
    pilot.look_again()
    there, screen = pilot.point("second"), play.screen_size()
    play.undo_screen()
    play.pause(2)
    play.fill_screen_with_page()
    pilot.look_again()
    here = pilot.pixel("first")
    stroke = orders.stroke(
        pilot.spot("first", 0.2), pilot.spot("first", 0.8), color="red", size=8
    )
    # A button that is down would let Safari scroll while its window gets smaller.
    pilot.start(
        orders.order(stroke),
        orders.order(
            orders.hold("shift"),
            orders.sleep(_BUSY_MS),
            orders.RELEASE,
            orders.move(pilot.spot("first")),
            orders.CLICK,
        ),
        orders.CUE,
        orders.PICTURE,
        orders.order(orders.move(pilot.spot_on(there, screen)), orders.CLICK),
    )
    play.wait_until("that Shift is down", lambda: play.held_input() == ("shift",))
    drawn = play.take_picture("drawn")
    red = ink_pictures.red_pixels(drawn, here)
    play.check("ink at first", passed=red > _INKED_PIXELS)
    play.resize_screen()
    play.wait_until(
        "words about the display",
        lambda: any("The display changed" in text for text in pilot.texts()),
    )
    play.see_nothing_held()
    changed = play.take_picture("changed")
    play.check("no ink any more", passed=ink_pictures.red_pixels(changed, here) == 0)
    dropped = (
        ("ink", cockpit.DONE),
        ("hold", cockpit.DONE),
        ("sleep", _OVERTAKEN),
        ("release", _OVERTAKEN),
        ("move", _OVERTAKEN),
        ("click", _OVERTAKEN),
    )
    pilot.see_results(*dropped)
    play.pause(_BUSY_SECONDS)
    pilot.see_clicks()
    play.fill_screen_with_page()
    play.pause(1)
    pilot.cue()
    pilot.see_results(*dropped, cockpit.MOVED, cockpit.CLICKED)
    play.keep_picture("seen", play.skydive.latest_picture(pilot.session().id))
    pilot.see_clicks("second")
    play.check("that Pilot is still on", passed=pilot.is_on())


@domain.mac_scene(
    "mac-pilot-stop-while-dragging",
    "Stop in the middle of a drag lets go of button and key at once",
    "Another session starts and works",
)
def _stopped_while_dragging(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(_hold_a_lot(pilot, orders.sleep(_BUSY_MS)))
    _see_a_lot_held(play, pilot)
    pilot.stop()
    _see_quiet_end(play, pilot)
    _see_works_again(play, pilot)


@domain.mac_scene(
    "mac-pilot-hang-up-while-dragging",
    "Skydive hangs up in the middle of a drag, and nothing stays pressed",
    "Another session starts and works",
)
def _hung_up_while_dragging(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(_hold_a_lot(pilot), orders.CUE, orders.order(orders.HANG_UP))
    _see_a_lot_held(play, pilot)
    pilot.cue()
    _see_quiet_end(play, pilot)
    _see_works_again(play, pilot)


@domain.mac_scene(
    "mac-pilot-lost-while-dragging",
    "When OpenAI vanishes in the middle of a drag, nothing stays pressed",
    "The sheet opens by itself and says so",
    "Try again there starts another session, which works",
)
def _lost_while_dragging(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(_hold_a_lot(pilot), orders.CUE, orders.DROP)
    _see_a_lot_held(play, pilot)
    pilot.cue()
    pilot.see_it_over("dropped")
    play.see("Pilot lost its connection to OpenAI")
    play.shoot("notice")
    play.see_microphone_free()
    pilot.try_again(_click(pilot, "second"))
    pilot.see_results(cockpit.MOVED, cockpit.CLICKED)
    pilot.see_clicks("second")


@domain.mac_scene(
    "mac-pilot-locked",
    "Locking the screen ends Pilot without a word, and lets go of all",
    "He clicks and types nothing on the locked screen",
    "Another session works after unlocking",
)
def _locked(play: mac_stage.MacStage) -> None:
    _end_by(play, play.lock)


@domain.mac_scene(
    "mac-pilot-display-off",
    "Pilot ends without a word when the display turns off, and lets go of all",
    "Another session works once it is back on",
)
def _display_off(play: mac_stage.MacStage) -> None:
    _end_by(play, play.turn_display_off)


@domain.mac_scene(
    "mac-pilot-screen-saver",
    "Pilot ends without a word when the screen saver starts, and lets go of all",
    "Another session works after it",
)
def _screen_saver(play: mac_stage.MacStage) -> None:
    _end_by(play, play.start_screen_saver)


def _end_by(play: mac_stage.MacStage, leave: Callable[[], None]) -> None:
    pilot = play.pilot().open_page()
    pilot.start(
        _hold_a_lot(
            pilot,
            orders.sleep(_BUSY_MS),
            orders.RELEASE,
            orders.move(pilot.spot("first")),
            orders.CLICK,
            orders.text(_TEXT),
            orders.hold("shift"),
        )
    )
    _see_a_lot_held(play, pilot)
    leave()
    play.wait_until(
        "that Skydive's session has ended", lambda: pilot.session().state == "ended"
    )
    play.see_nothing_held()
    play.pause(_BUSY_SECONDS)
    held = play.held_input()
    play.check(f"nothing that went on meanwhile, not {held}", passed=not held)
    play.unlock()
    _see_quiet_end(play, pilot)
    _see_no_click_on_first(play, pilot)
    _see_works_again(play, pilot)


@domain.mac_scene(
    "mac-pilot-control-taken-away",
    "Without leave to use the Mac any more, Pilot ends and the sheet says so",
    "Nothing stays pressed",
)
def _control_taken_away(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(_hold_a_lot(pilot, orders.sleep(_BUSY_MS)))
    _see_a_lot_held(play, pilot)
    play.take_permission("PostEvent")
    pilot.see_it_over("client_left")
    play.see("Pilot needs control of your Mac")
    play.shoot("notice")
    play.see_microphone_free()


@domain.mac_scene(
    "mac-pilot-crashed",
    "When Apollo crashes in the middle of a drag, nothing stays pressed",
    "Another session works once Apollo is open again",
)
def _crashed(play: mac_stage.MacStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(_hold_a_lot(pilot, orders.sleep(_BUSY_MS)))
    _see_a_lot_held(play, pilot)
    play.crash_apollo()
    play.see_nothing_held()
    play.see_microphone_free()
    play.restart_apollo()
    play.check("no banner", passed=not pilot.is_on())
    _see_works_again(play, pilot)


CHAPTER = domain.Chapter(
    "Pilot on the Mac",
    (
        _for_the_first_time,
        _without_control,
        _without_the_screen,
        _at_once,
        _without_the_sheet,
        _clicking,
        _dragging,
        _stroking,
        _scrolling_back,
        _pressing_keys,
        _typing_on_a_german_keyboard,
        _typing_on_a_russian_keyboard,
        _in_a_password_field,
        _clicking_through_ink,
        _in_full_screen,
        _dragging_the_banner,
        _using_tools,
        _with_apollo_in_front,
        _moving_while_asked,
        _asked_too_much,
        _asked_unseen,
        _asked_and_then_unseen,
        _outdated,
        _taken_over_while_dragging,
        _user_holding,
        _user_typing,
        _on_another_display,
        _stopped_while_dragging,
        _hung_up_while_dragging,
        _lost_while_dragging,
        _locked,
        _display_off,
        _screen_saver,
        _control_taken_away,
        _crashed,
    ),
)
