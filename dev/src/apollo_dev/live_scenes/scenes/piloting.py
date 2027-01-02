from __future__ import annotations

from typing import TYPE_CHECKING

from PIL import Image, ImageChops

from apollo_dev.live_scenes import cockpit, domain, lines, orders

if TYPE_CHECKING:
    import pathlib

    from apollo_dev.device import domain as device_domain
    from apollo_dev.live_scenes import practice_page, stage

_NEAR = 4.0
_RESTED_MS = 1000
_WORDS = "Grüße 👋🏽 an 2 Leute"
_RED = (220, 38, 38)
_COLOR_TOLERANCE = 40
_INKED_PIXELS = 300
_REACH = 40
_HERMES_SECONDS = 180
_BELOW_BARS = 300
_INK_SIZE = 8
_THIN = 2
_DONE = "succeeded"
_MOVE = ("move", _DONE)
_CLICK = ("click", _DONE)
_CANCEL = (165, 64)
_DO_IT_NOW = (75, 64)
_OFFLINE_SECONDS = 90
_SETTINGS = "com.android.settings"
_LAUNCHER = "com.google.android.apps.nexuslauncher"
_REQUEST = "When does the train to Hamburg leave?"
_ANSWER = "It leaves at ten past nine."


def _board(play: stage.Stage) -> cockpit.Cockpit:
    pilot = cockpit.Cockpit(play)
    pilot.open_page()
    return pilot


def _is_in_front(play: stage.Stage, app: str) -> bool:
    return any(
        "topResumedActivity" in line and app in line
        for line in play.shell("dumpsys activity activities").splitlines()
    )


def _is_near(one: float, other: float) -> bool:
    return abs(one - other) <= _NEAR


def _is_drag(
    report: practice_page.Report, start: cockpit.Spot, end: cockpit.Spot
) -> bool:
    found = (*report["from"], *report["to"])
    return all(map(_is_near, found, (*start, *end)))


def _square(picture: pathlib.Path, at: device_domain.Point) -> Image.Image:
    with Image.open(picture) as image:
        return image.convert("RGB").crop(
            (at.x - _REACH, at.y - _REACH, at.x + _REACH, at.y + _REACH)
        )


def _pixels(square: Image.Image, color: tuple[int, int, int]) -> int:
    """Count the pixels that are close to a color."""
    parts = ImageChops.difference(square, Image.new("RGB", square.size, color)).split()
    farthest = ImageChops.lighter(ImageChops.lighter(parts[0], parts[1]), parts[2])
    return sum(farthest.histogram()[:_COLOR_TOLERANCE])


def _thickness(picture: pathlib.Path, at: device_domain.Point) -> int:
    """Measure a red stroke that lies across."""
    square = _square(picture, at)
    return _pixels(square.crop((_REACH, 0, _REACH + 1, square.height)), _RED)


def _red_pixels(picture: pathlib.Path, at: device_domain.Point) -> int:
    return _pixels(_square(picture, at), _RED)


def _reds(picture: pathlib.Path) -> int:
    """Count the red pixels below the bars of Android and Chrome, which have some."""
    with Image.open(picture) as image:
        below = image.convert("RGB").crop((0, _BELOW_BARS, image.width, image.height))
    return _pixels(below, _RED)


def _changed_pixels(
    before: pathlib.Path, after: pathlib.Path, at: device_domain.Point
) -> int:
    change = ImageChops.difference(_square(before, at), _square(after, at))
    return change.width * change.height - _pixels(change, (0, 0, 0))


@domain.scene(
    "pilot-tap",
    "Pilot taps what Skydive clicks, and a right click is a long press",
    "Two quick clicks are two taps",
    "While he is on, his bar with Stop is on the screen",
)
def _tapping(play: stage.Stage) -> None:
    pilot = _board(play)
    pilot.start(
        orders.order(orders.move(pilot.spot("first", 0.25)), orders.CLICK),
        orders.RESULTS,
        orders.order(orders.move(pilot.spot("second")), orders.RIGHT_CLICK),
        orders.RESULTS,
        orders.order(orders.move(pilot.spot("first")), orders.CLICK, orders.CLICK),
    )
    pilot.see_results(_MOVE, _CLICK, _MOVE, _CLICK, _MOVE, _CLICK, _CLICK)
    down = pilot.wait_for_report("down", lambda it: it["on"] == "first")
    x, y = pilot.on_page("first", 0.25)
    play.check(
        f"a touch at {x:.0f}, {y:.0f}, not at {down['x']:.0f}, {down['y']:.0f}",
        passed=_is_near(down["x"], x) and _is_near(down["y"], y),
    )
    pilot.wait_for_report("long press", lambda it: it["on"] == "second")
    pilot.see_clicks("first", "first", "first")
    play.check("Pilot's bar", passed=play.control_bar() is not None)
    play.shoot("tapped")


@domain.scene(
    "pilot-type",
    "Pilot types symbols and emoji, which arrive in pieces, into the field",
    "Ctrl+A and a new text replace it, and Enter sends it",
)
def _typing(play: stage.Stage) -> None:
    pilot = _board(play)
    pilot.start(
        orders.order(orders.move(pilot.spot("name")), orders.CLICK),
        orders.RESULTS,
        orders.order(orders.text(_WORDS), in_pieces=True),
        orders.RESULTS,
        orders.CUE,
        orders.order(orders.hold("ctrl")),
        orders.order(orders.letter("a"), orders.RELEASE),
        orders.order(orders.text("Maria")),
        orders.order(orders.press("backspace"), orders.press("enter")),
    )
    pilot.see_results(_MOVE, _CLICK, ("text", _DONE))
    pilot.wait_for_report("typed", lambda it: it["text"] == _WORDS)
    play.shoot("typed")
    pilot.cue()
    pilot.wait_for_report("entered", lambda it: it["text"] == "Mari")
    pilot.see_results(
        _MOVE,
        _CLICK,
        ("text", _DONE),
        ("hold", _DONE),
        ("press", _DONE),
        ("release", _DONE),
        ("text", _DONE),
        ("press", _DONE),
        ("press", _DONE),
    )
    play.check(
        f"Ctrl held and let go, not {pilot.held_keys()}",
        passed=pilot.held_keys() == [[], ["ctrl"], []],
    )


@domain.scene(
    "pilot-scroll",
    "The page moves up as far as Skydive scrolls, which is a negative dy",
    "A click that Skydive chose before that is refused, and a fresh one works",
)
def _scrolling(play: stage.Stage) -> None:
    distance = 500
    pilot = _board(play)
    middle = pilot.spot("field")
    pilot.start(
        orders.order(orders.move(pilot.spot("second", 1.4)), orders.scroll(-distance)),
        orders.RESULTS,
        orders.order(orders.move(middle), orders.CLICK, seen_ago=3),
        orders.RESULTS,
        orders.PICTURE,
        orders.order(orders.move(middle), orders.CLICK),
    )
    pilot.see_results(
        _MOVE, ("scroll", _DONE), _MOVE, ("click", "failed stale_input"), _MOVE, _CLICK
    )
    wanted = pilot.page_pixels(distance)
    scrolled = pilot.wait_for_report("scrolled")["y"]
    play.check(
        f"a page that moved by {wanted:.0f}, not {scrolled:.0f}",
        passed=abs(scrolled - wanted) < wanted / 10,
    )
    pilot.see_clicks("")
    play.shoot("scrolled")


@domain.scene(
    "pilot-scroll-sideways",
    "A positive dx shows what is further right, and a negative one goes back",
)
def _scrolling_sideways(play: stage.Stage) -> None:
    distance = 300
    pilot = _board(play)
    there = orders.move(pilot.spot("row"))
    pilot.start(
        orders.order(there, orders.scroll(dx=distance)),
        orders.RESULTS,
        orders.order(there, orders.scroll(dx=-distance)),
    )
    pilot.see_results(_MOVE, ("scroll", _DONE), _MOVE, ("scroll", _DONE))
    wanted = pilot.page_pixels(distance)
    slack = wanted / 10
    pilot.wait_for_report("row scrolled", lambda it: abs(it["x"] - wanted) < slack)
    pilot.wait_for_report("row scrolled", lambda it: it["x"] < slack)


@domain.scene(
    "pilot-drag",
    "After a rest, Pilot picks something up before he moves it",
    "Without one, he swipes at once",
)
def _dragging(play: stage.Stage) -> None:
    pilot = _board(play)
    left, right = ("field", 0.2, 0.3), ("field", 0.8, 0.7)
    pilot.start(
        orders.order(
            orders.move(pilot.spot(*left)),
            orders.GRAB,
            orders.sleep(700),
            orders.move(pilot.spot(*right)),
            orders.RELEASE,
        ),
        orders.RESULTS,
        orders.PICTURE,
        orders.order(orders.move(pilot.spot(*right)), orders.GRAB),
        orders.order(orders.move(pilot.spot(*left)), orders.RELEASE),
    )
    pilot.see_results(
        _MOVE,
        ("drag", _DONE),
        ("sleep", _DONE),
        _MOVE,
        ("release", _DONE),
        _MOVE,
        ("drag", _DONE),
        _MOVE,
        ("release", _DONE),
    )
    start, end = pilot.on_page(*left), pilot.on_page(*right)
    drag = pilot.wait_for_report("dragged", lambda it: _is_drag(it, start, end))
    swipe = pilot.wait_for_report("dragged", lambda it: _is_drag(it, end, start))
    times = (drag["ms"], swipe["ms"])
    play.check(
        f"a rest before the drag and none before the swipe, not {times} ms",
        passed=times[0] > _RESTED_MS > times[1],
    )
    play.shoot("dragged")


@domain.scene(
    "pilot-ink",
    "Skydive's stroke and words are on the screen, in the right place and colour",
    "Clearing takes them away",
)
def _drawing(play: stage.Stage) -> None:
    pilot = _board(play)
    left, right = ("field", 0.2), ("field", 0.8)
    stroke = orders.stroke(
        pilot.spot(*left), pilot.spot(*right), color="red", size=_INK_SIZE
    )
    pilot.start(
        orders.order(stroke),
        orders.order(orders.note(pilot.spot("first"), "Look here"), in_pieces=True),
        orders.CUE,
        orders.order(orders.CLEAR_INK),
    )
    ink = ("ink", _DONE)
    pilot.see_results(ink, ink)
    play.pause(1)
    drawn = play.take_picture("drawn")
    middle = pilot.point("field")
    beside = pilot.point("field", 0.5, 0.1)
    play.check("a red stroke", passed=_red_pixels(drawn, middle) > _INKED_PIXELS)
    thick = _thickness(drawn, middle)
    wanted = pilot.screen_pixels(_INK_SIZE)
    play.check(
        f"a stroke {wanted:.0f} thick, not {thick}", passed=abs(thick - wanted) <= _THIN
    )
    play.check("no red beside it", passed=_red_pixels(drawn, beside) == 0)
    pilot.cue()
    pilot.see_results(ink, ink, ("annotations.clear", _DONE))
    play.pause(1)
    cleared = play.take_picture("cleared")
    written = _changed_pixels(drawn, cleared, pilot.point("first"))
    play.check("words that were there before", passed=written > _INKED_PIXELS)
    play.check("no red any more", passed=_red_pixels(cleared, middle) == 0)
    pilot.see_clicks()


def _ask_first(pilot: cockpit.Cockpit, seconds: int, *after: orders.Step) -> None:
    what = orders.confirm(pilot.spot("first"), seconds, "send message")
    pilot.start(orders.order(what), *after)
    pilot.see_card()


@domain.scene(
    "pilot-confirm-in-time",
    "The card counts down, and then Pilot taps by himself",
    "Nobody reports that, as Skydive refuses to hear it",
    "What Skydive ordered after it waited meanwhile and isn't too late",
)
def _confirming_in_time(play: stage.Stage) -> None:
    pilot = _board(play)
    click = orders.order(orders.move(pilot.spot("second")), orders.CLICK)
    _ask_first(pilot, 25, click)
    play.shoot("asked")
    play.pause(10)
    pilot.see_clicks()
    pilot.wait_for_report("click")
    pilot.see_no_card()
    pilot.see_results(("confirm", "no result"), _MOVE, _CLICK)
    pilot.see_clicks("first", "second")


@domain.scene("pilot-confirm-now", "Do it now taps at once, without the countdown")
def _confirming_now(play: stage.Stage) -> None:
    pilot = _board(play)
    _ask_first(pilot, 600)
    pilot.touch_card(*_DO_IT_NOW)
    pilot.see_no_card()
    pilot.see_clicks("first")
    pilot.see_results(("confirm", "no result"))


@domain.scene(
    "pilot-confirm-cancel",
    "Cancel keeps Pilot from tapping, and from what he was told to do after it",
    "He does what Skydive tells him next",
)
def _cancelling(play: stage.Stage) -> None:
    pilot = _board(play)
    click = orders.order(orders.move(pilot.spot("second")), orders.CLICK)
    _ask_first(pilot, 600, click, orders.CUE, orders.PICTURE, click)
    pilot.touch_card(*_CANCEL)
    pilot.see_no_card()
    declined = (
        ("confirm", "skipped review_cancelled"),
        _MOVE,
        ("click", "skipped review_cancelled"),
    )
    pilot.see_results(*declined)
    pilot.see_clicks()
    pilot.cue()
    pilot.see_results(*declined, _MOVE, _CLICK)
    pilot.see_clicks("second")


@domain.scene(
    "pilot-confirm-withdrawn", "The card goes without a tap when Skydive cancels it"
)
def _withdrawing(play: stage.Stage) -> None:
    pilot = _board(play)
    _ask_first(pilot, 600, orders.CUE, orders.order(orders.CANCEL_CONFIRM))
    pilot.cue()
    pilot.see_no_card()
    pilot.see_results(
        ("confirm", "skipped review_cancelled"), ("confirm.cancel", _DONE)
    )
    pilot.see_clicks()


@domain.scene(
    "pilot-tools",
    "read_screen returns the words on the page",
    "open_link opens the page, and open_app opens Settings but not Apollo",
)
def _using_tools(play: stage.Stage) -> None:
    pilot = _board(play)
    link = f"{play.page.url}/linked"
    pilot.start(
        orders.calls("read_screen"),
        orders.RESULTS,
        orders.calls("open_link", link=link),
        orders.RESULTS,
        orders.CUE,
        orders.calls("open_app", name="Apollo Dev"),
        orders.calls("open_app", name="No Such App"),
        orders.RESULTS,
        orders.calls("open_app", name="Settings"),
    )
    pilot.wait_for_report("opened", lambda it: it["path"] == "/linked")
    pilot.cue()
    play.wait_until(
        "Settings in front",
        lambda: _is_in_front(play, _SETTINGS),
    )
    play.wait_until(
        "an answer of every tool",
        lambda: (
            [tool.status for tool in pilot.session().tools]
            == [_DONE, _DONE, "failed", "failed", _DONE]
        ),
    )
    read, _, apollo, _, _ = (tool.output or "" for tool in pilot.session().tools)
    for words in ("Practice page", "First button", "Drag here"):
        play.check(f"{words!r} in {read!r}", passed=words in read)
    play.check(
        f"a refusal to open Apollo, not {apollo!r}",
        passed=apollo == "Only the user may open Apollo.",
    )
    play.pause(2)
    play.shoot("settings")


@domain.scene("pilot-leave-app", "Win is the home screen, and Escape is Android's Back")
def _leaving(play: stage.Stage) -> None:
    pilot = _board(play)
    pilot.start(
        orders.order(orders.press("win")),
        orders.RESULTS,
        orders.CUE,
        orders.calls("open_app", name="Settings"),
        orders.RESULTS,
        orders.CUE,
        orders.order(orders.press("escape")),
    )
    play.wait_until("the home screen", lambda: _is_in_front(play, _LAUNCHER))
    pilot.cue()
    play.wait_until("Settings in front", lambda: _is_in_front(play, _SETTINGS))
    pilot.cue()
    pilot.see_results(("press", _DONE), ("press", _DONE))
    play.wait_until("Settings gone", lambda: not _is_in_front(play, _SETTINGS))


@domain.scene(
    "pilot-ask-hermes",
    "Hermes gets what Skydive asks for, and his answer reaches Skydive",
)
def _asking_hermes(play: stage.Stage) -> None:
    pilot = _board(play)
    play.script_hermes(lines.answers(_ANSWER))
    pilot.start(orders.calls("ask_hermes", request=_REQUEST))
    play.wait_until(
        "that Hermes gets the request",
        lambda: play.hermes_was_asked(_REQUEST),
        _HERMES_SECONDS,
    )
    play.wait_until(
        "the answer", lambda: any(_ANSWER in text for text in pilot.texts())
    )
    (asked,) = pilot.session().tools
    play.check(f"an accepted request, not {asked}", passed=asked.status == _DONE)
    play.check(
        f"no words from the page in {asked.output!r}",
        passed="Practice page" not in (asked.output or ""),
    )


@domain.scene(
    "pilot-turned-display",
    "Turning the device takes the ink away, and Skydive hears why",
)
def _turning(play: stage.Stage) -> None:
    pilot = _board(play)
    left, right = ("field", 0.2), ("field", 0.8)
    stroke = orders.stroke(
        pilot.spot(*left), pilot.spot(*right), color="red", size=_INK_SIZE
    )
    pilot.start(orders.order(stroke))
    pilot.see_results(("ink", _DONE))
    play.turn_device(is_sideways=True)
    play.wait_until(
        "words about the turn",
        lambda: any("The screen turned" in text for text in pilot.texts()),
    )
    play.pause(2)
    turned = play.take_picture("turned")
    play.check("no ink any more", passed=_reds(turned) == 0)


@domain.scene(
    "pilot-stop",
    "Stop ends the session at once, and nothing more is tapped",
    "Bar, ink and microphone are gone",
)
def _stopping(play: stage.Stage) -> None:
    pilot = _board(play)
    pilot.start(
        orders.order(orders.sleep(8000), orders.move(pilot.spot("first")), orders.CLICK)
    )
    play.wait_until("the order", lambda: bool(pilot.results()))
    play.touch_control_bar()
    pilot.see_it_over("client_left")
    play.see_microphone_free()
    play.pause(8)
    pilot.see_clicks()
    play.must_not_see("Pilot lost")
    play.shoot("over")


@domain.scene(
    "pilot-user-touch",
    "A touch by the user drops what Pilot was about to do, and his ink",
    "Skydive hears it, and Pilot goes on with the next order",
)
def _touching(play: stage.Stage) -> None:
    pilot = _board(play)
    left, right = ("field", 0.2), ("field", 0.8)
    stroke = orders.stroke(
        pilot.spot(*left), pilot.spot(*right), color="red", size=_INK_SIZE
    )
    pilot.start(
        orders.order(stroke),
        orders.RESULTS,
        orders.order(orders.sleep(9000)),
        orders.order(orders.move(pilot.spot("first")), orders.CLICK),
        orders.CUE,
        orders.PICTURE,
        orders.order(orders.move(pilot.spot("first")), orders.CLICK),
    )
    play.wait_until("the orders", lambda: ("click", "no result") in pilot.results())
    play.pause(2)
    play.touch(pilot.point("second"))
    dropped = (
        ("ink", _DONE),
        ("sleep", "skipped user_input"),
        ("move", "skipped user_input"),
        ("click", "skipped user_input"),
    )
    pilot.see_results(*dropped)
    play.check(
        f"words about the touch in {pilot.texts()}",
        passed=any("was dropped" in text for text in pilot.texts()),
    )
    wiped = play.take_picture("touched")
    play.check("no ink any more", passed=_red_pixels(wiped, pilot.point("field")) == 0)
    play.pause(9)
    pilot.see_clicks("second")
    pilot.cue()
    pilot.see_results(*dropped, _MOVE, _CLICK)
    pilot.see_clicks("second", "first")


@domain.scene(
    "pilot-user-touch-mid-batch",
    "A touch between the steps of one order drops the steps that are left",
    "Skydive also hears which steps were done",
)
def _touching_mid_batch(play: stage.Stage) -> None:
    pilot = _board(play)
    first = orders.move(pilot.spot("first"))
    pilot.start(orders.order(first, orders.CLICK, orders.sleep(9000), orders.CLICK))
    pilot.wait_for_report("click")
    play.touch(pilot.point("second"))
    pilot.see_results(
        _MOVE, _CLICK, ("sleep", "skipped user_input"), ("click", "skipped user_input")
    )
    play.pause(9)
    pilot.see_clicks("first", "second")


@domain.scene("pilot-hang-up", "Skydive hangs up, and nothing of Pilot is left")
def _hanging_up(play: stage.Stage) -> None:
    pilot = _board(play)
    pilot.start(orders.CUE, orders.order(orders.HANG_UP))
    pilot.cue()
    pilot.see_it_over("client_left")
    play.see_microphone_free()
    play.must_not_see("Pilot lost")
    play.shoot("over")


@domain.scene(
    "pilot-lost-by-openai",
    "When OpenAI vanishes, an open question goes and nothing is tapped",
    "The card says that Pilot lost its connection to OpenAI",
)
def _lost_by_openai(play: stage.Stage) -> None:
    pilot = _board(play)
    _ask_first(pilot, 600, orders.CUE, orders.DROP)
    pilot.cue()
    pilot.see_it_over("dropped")
    play.see("Pilot lost its connection to OpenAI")
    play.shoot("notice")
    play.see_microphone_free()
    pilot.see_clicks()


@domain.scene(
    "pilot-offline",
    "Offline, Pilot ends and the card says that the device lost its connection",
)
def _offline(play: stage.Stage) -> None:
    pilot = _board(play)
    pilot.start(orders.CUE)
    play.set_offline(is_offline=True)
    play.wait_until(
        "that Pilot's bar is gone",
        lambda: play.control_bar() is None,
        _OFFLINE_SECONDS,
    )
    play.see("Pilot ended because the device lost its connection")
    play.shoot("notice")
    play.see_microphone_free()


CHAPTER = domain.Chapter(
    "Pilot",
    (
        _tapping,
        _typing,
        _scrolling,
        _scrolling_sideways,
        _dragging,
        _drawing,
        _confirming_in_time,
        _confirming_now,
        _cancelling,
        _withdrawing,
        _using_tools,
        _leaving,
        _asking_hermes,
        _turning,
        _stopping,
        _touching,
        _touching_mid_batch,
        _hanging_up,
        _lost_by_openai,
        _offline,
    ),
    not_on_mac="Pilot's scenes for the Mac come with its own tasks.",
)
