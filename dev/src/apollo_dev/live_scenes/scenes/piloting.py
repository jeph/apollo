from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.live_scenes import cockpit, domain, ink_pictures, lines, orders

if TYPE_CHECKING:
    from apollo_dev.live_scenes import shared_stage, stage

_RESTED_MS = 1000
_WORDS = "Grüße 👋🏽 an 2 Leute"
_INKED_PIXELS = 300
_HERMES_SECONDS = 180
# Those of Android and Chrome have some red of their own.
_BELOW_BARS = 300
_INK_SIZE = 8
_THIN = 2
_OFFLINE_SECONDS = 90
# Where the sheet lies, while the page has nothing there.
_ONLY_SHEET = (0.05, 0.88, 0.3, 0.97)
_SAME_BRIGHTNESS = 6
_SETTINGS = "com.android.settings"
_LAUNCHER = "com.google.android.apps.nexuslauncher"
_REQUEST = "When does the train to Hamburg leave?"
_ANSWER = "It leaves at ten past nine."


def _is_in_front(play: stage.Stage, app: str) -> bool:
    return any(
        "topResumedActivity" in line and app in line
        for line in play.shell("dumpsys activity activities").splitlines()
    )


@domain.shared_scene(
    "pilot-tap",
    "Pilot taps what Skydive clicks, and a right click is a long press",
    "Two quick clicks are two taps",
    "While he is on, his bar with Stop is on the screen",
)
def _tapping(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(
        orders.order(orders.move(pilot.spot("first", 0.25)), orders.CLICK),
        orders.RESULTS,
        orders.order(orders.move(pilot.spot("second")), orders.RIGHT_CLICK),
        orders.RESULTS,
        orders.order(orders.move(pilot.spot("first")), orders.CLICK, orders.CLICK),
    )
    pilot.see_results(
        cockpit.MOVED,
        cockpit.CLICKED,
        cockpit.MOVED,
        cockpit.CLICKED,
        cockpit.MOVED,
        cockpit.CLICKED,
        cockpit.CLICKED,
    )
    down = pilot.wait_for_report("down", lambda it: it["on"] == "first")
    x, y = pilot.on_page("first", 0.25)
    play.check(
        f"a touch at {x:.0f}, {y:.0f}, not at {down['x']:.0f}, {down['y']:.0f}",
        passed=cockpit.is_near(down["x"], x) and cockpit.is_near(down["y"], y),
    )
    pilot.wait_for_report("long press", lambda it: it["on"] == "second")
    pilot.see_clicks("first", "first", "first")
    play.check("Pilot's bar", passed=pilot.is_on())
    play.shoot("tapped")


@domain.scene(
    "pilot-early-order",
    "An early order waits until the sheet has left, and so does the first picture",
    "A question that Skydive withdrew meanwhile never gets a tap",
    not_on_mac="mac-pilot-at-once and mac-pilot-first-picture check it there.",
)
def _ordering_early(play: stage.Stage) -> None:
    pilot = play.pilot().open_page()
    page = play.take_picture("page")
    first = orders.order(orders.move(pilot.spot("first")), orders.CLICK)
    question = orders.confirm(pilot.spot("second"), 6, "send message")
    pilot.start_with(
        orders.calls("read_screen"),
        first,
        orders.order(question),
        orders.order(orders.CANCEL_CONFIRM),
    )
    pilot.see_results(
        cockpit.MOVED,
        cockpit.CLICKED,
        ("confirm", "skipped review_cancelled"),
        ("confirm.cancel", cockpit.DONE),
    )
    play.wait_until(
        "that the page is read",
        lambda: [tool.status for tool in pilot.session().tools] == [cockpit.DONE],
    )
    pilot.see_clicks("first")
    seen = play.keep_picture(
        "seen-first", play.skydive.first_picture(pilot.session().id)
    )
    change = ink_pictures.brightness_change(page, seen, _ONLY_SHEET)
    play.check(
        f"the page alone in the first picture, not a change by {change:.0f}",
        passed=change < _SAME_BRIGHTNESS,
    )


@domain.shared_scene(
    "pilot-type",
    "Pilot types symbols and emoji, which arrive in pieces, into the field",
    "Selecting everything and a new text replace it, and Enter sends it",
)
def _typing(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(
        orders.order(orders.move(pilot.spot("name")), orders.CLICK),
        orders.RESULTS,
        orders.order(orders.text(_WORDS), in_pieces=True),
        orders.RESULTS,
        orders.CUE,
        orders.order(orders.hold(pilot.command_key)),
        orders.order(orders.letter("a"), orders.RELEASE),
        orders.order(orders.text("Maria")),
        orders.order(orders.press("backspace"), orders.press("enter")),
    )
    pilot.see_results(cockpit.MOVED, cockpit.CLICKED, ("text", cockpit.DONE))
    pilot.wait_for_report("typed", lambda it: it["text"] == _WORDS)
    play.shoot("typed")
    pilot.cue()
    pilot.wait_for_report("entered", lambda it: it["text"] == "Mari")
    pilot.see_results(
        cockpit.MOVED,
        cockpit.CLICKED,
        ("text", cockpit.DONE),
        ("hold", cockpit.DONE),
        ("press", cockpit.DONE),
        ("release", cockpit.DONE),
        ("text", cockpit.DONE),
        ("press", cockpit.DONE),
        ("press", cockpit.DONE),
    )
    play.check(
        f"{pilot.command_key} held and let go, not {pilot.held_keys()}",
        passed=pilot.held_keys() == [[], [pilot.command_key], []],
    )


@domain.shared_scene(
    "pilot-scroll",
    "The page moves up as far as Skydive scrolls, which is a negative dy",
    "A click that Skydive chose before that is refused, and a fresh one works",
)
def _scrolling(play: shared_stage.SharedStage) -> None:
    distance = 500
    pilot = play.pilot().open_page()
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
        cockpit.MOVED,
        ("scroll", cockpit.DONE),
        cockpit.MOVED,
        ("click", "failed stale_input"),
        cockpit.MOVED,
        cockpit.CLICKED,
    )
    wanted = pilot.page_pixels(distance)
    scrolled = pilot.wait_for_report("scrolled")["y"]
    play.check(
        f"a page that moved by {wanted:.0f}, not {scrolled:.0f}",
        passed=abs(scrolled - wanted) < wanted / 10,
    )
    pilot.see_clicks("")
    play.shoot("scrolled")


@domain.shared_scene(
    "pilot-scroll-sideways",
    "A positive dx shows what is further right, and a negative one goes back",
)
def _scrolling_sideways(play: shared_stage.SharedStage) -> None:
    distance = 300
    pilot = play.pilot().open_page()
    there = orders.move(pilot.spot("row"))
    pilot.start(
        orders.order(there, orders.scroll(dx=distance)),
        orders.RESULTS,
        orders.order(there, orders.scroll(dx=-distance)),
    )
    pilot.see_results(
        cockpit.MOVED, ("scroll", cockpit.DONE), cockpit.MOVED, ("scroll", cockpit.DONE)
    )
    wanted = pilot.page_pixels(distance)
    slack = wanted / 10
    pilot.wait_for_report("row scrolled", lambda it: abs(it["x"] - wanted) < slack)
    pilot.wait_for_report("row scrolled", lambda it: it["x"] < slack)


@domain.scene(
    "pilot-drag",
    "After a rest, Pilot picks something up before he moves it",
    "Without one, he swipes at once",
    not_on_mac="A mouse has no swipe. mac-pilot-drag drags with one.",
)
def _dragging(play: stage.Stage) -> None:
    pilot = play.pilot().open_page()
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
        cockpit.MOVED,
        ("drag", cockpit.DONE),
        ("sleep", cockpit.DONE),
        cockpit.MOVED,
        ("release", cockpit.DONE),
        cockpit.MOVED,
        ("drag", cockpit.DONE),
        cockpit.MOVED,
        ("release", cockpit.DONE),
    )
    start, end = pilot.on_page(*left), pilot.on_page(*right)
    drag = pilot.wait_for_drag(start, end)
    swipe = pilot.wait_for_drag(end, start)
    times = (drag["ms"], swipe["ms"])
    play.check(
        f"a rest before the drag and none before the swipe, not {times} ms",
        passed=times[0] > _RESTED_MS > times[1],
    )
    play.shoot("dragged")


@domain.shared_scene(
    "pilot-ink",
    "Skydive's stroke and words are on the screen, in the right place and colour",
    "Clearing takes them away",
)
def _drawing(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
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
    ink = ("ink", cockpit.DONE)
    pilot.see_results(ink, ink)
    play.pause(1)
    drawn = play.take_picture("drawn")
    middle = pilot.pixel("field")
    beside = pilot.pixel("field", 0.5, 0.1)
    play.check(
        "a red stroke", passed=ink_pictures.red_pixels(drawn, middle) > _INKED_PIXELS
    )
    thick = ink_pictures.red_thickness(drawn, middle)
    wanted = pilot.pixels(_INK_SIZE)
    play.check(
        f"a stroke {wanted:.0f} thick, not {thick}", passed=abs(thick - wanted) <= _THIN
    )
    play.check("no red beside it", passed=ink_pictures.red_pixels(drawn, beside) == 0)
    pilot.cue()
    pilot.see_results(ink, ink, ("annotations.clear", cockpit.DONE))
    play.pause(1)
    cleared = play.take_picture("cleared")
    written = ink_pictures.changed_pixels(drawn, cleared, pilot.pixel("first"))
    play.check("words that were there before", passed=written > _INKED_PIXELS)
    play.check("no red any more", passed=ink_pictures.red_pixels(cleared, middle) == 0)
    pilot.see_clicks()


@domain.shared_scene(
    "pilot-confirm-in-time",
    "The card counts down, and then Pilot taps by himself",
    "Nobody reports that, as Skydive refuses to hear it",
    "What Skydive ordered after it waited meanwhile and isn't too late",
)
def _confirming_in_time(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
    click = orders.order(orders.move(pilot.spot("second")), orders.CLICK)
    pilot.ask_first(25, click)
    play.shoot("asked")
    play.pause(10)
    pilot.see_clicks()
    pilot.wait_for_report("click")
    pilot.see_no_question()
    pilot.see_results(("confirm", "no result"), cockpit.MOVED, cockpit.CLICKED)
    pilot.see_clicks("first", "second")


@domain.shared_scene(
    "pilot-confirm-now", "Do it now taps at once, without the countdown"
)
def _confirming_now(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
    pilot.ask_first(600)
    pilot.answer(may_go_on=True)
    pilot.see_no_question()
    pilot.see_clicks("first")
    pilot.see_results(("confirm", "no result"))


@domain.shared_scene(
    "pilot-confirm-cancel",
    "Cancel keeps Pilot from tapping, and from what he was told to do after it",
    "He does what Skydive tells him next",
)
def _cancelling(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
    click = orders.order(orders.move(pilot.spot("second")), orders.CLICK)
    pilot.ask_first(600, click, orders.CUE, orders.PICTURE, click)
    pilot.answer(may_go_on=False)
    pilot.see_no_question()
    declined = (
        ("confirm", "skipped review_cancelled"),
        cockpit.MOVED,
        ("click", "skipped review_cancelled"),
    )
    pilot.see_results(*declined)
    pilot.see_clicks()
    pilot.cue()
    pilot.see_results(*declined, cockpit.MOVED, cockpit.CLICKED)
    pilot.see_clicks("second")


@domain.scene(
    "pilot-confirm-too-long",
    "A question that doesn't fit says so, and no answer means no",
    "It offers only Cancel",
    not_on_mac="mac-pilot-confirm-too-long asks it there.",
)
def _asking_too_much(play: stage.Stage) -> None:
    pilot = play.pilot().open_page()
    pilot.ask_first(20, action="send " + "a very long message " * 120)
    play.shoot("asked")
    pilot.see_no_question()
    pilot.see_results(("confirm", "skipped review_cancelled"))
    pilot.see_clicks()


@domain.shared_scene(
    "pilot-confirm-withdrawn", "The card goes without a tap when Skydive cancels it"
)
def _withdrawing(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
    pilot.ask_first(600, orders.CUE, orders.order(orders.CANCEL_CONFIRM))
    pilot.cue()
    pilot.see_no_question()
    pilot.see_results(
        ("confirm", "skipped review_cancelled"), ("confirm.cancel", cockpit.DONE)
    )
    pilot.see_clicks()


@domain.scene(
    "pilot-tools",
    "read_screen returns the words on the page",
    "open_link opens the page, and open_app opens Settings but not Apollo",
    not_on_mac="The apps are Android's. mac-pilot-tools uses the Mac's.",
)
def _using_tools(play: stage.Stage) -> None:
    pilot = play.pilot().open_page()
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
            == [cockpit.DONE, cockpit.DONE, "failed", "failed", cockpit.DONE]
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


@domain.scene(
    "pilot-leave-app",
    "Win is the home screen, and Escape is Android's Back",
    not_on_mac="A Mac has neither.",
)
def _leaving(play: stage.Stage) -> None:
    pilot = play.pilot().open_page()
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
    pilot.see_results(("press", cockpit.DONE), ("press", cockpit.DONE))
    play.wait_until("Settings gone", lambda: not _is_in_front(play, _SETTINGS))


@domain.shared_scene(
    "pilot-ask-hermes",
    "Hermes gets what Skydive asks for, and his answer reaches Skydive",
)
def _asking_hermes(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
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
    play.check(f"an accepted request, not {asked}", passed=asked.status == cockpit.DONE)
    play.check(
        f"no words from the page in {asked.output!r}",
        passed="Practice page" not in (asked.output or ""),
    )


@domain.scene(
    "pilot-turned-display",
    "Turning the device takes the ink away, and Skydive hears why",
    not_on_mac="Nobody turns a computer. mac-pilot-other-display changes its size.",
)
def _turning(play: stage.Stage) -> None:
    pilot = play.pilot().open_page()
    left, right = ("field", 0.2), ("field", 0.8)
    stroke = orders.stroke(
        pilot.spot(*left), pilot.spot(*right), color="red", size=_INK_SIZE
    )
    pilot.start(orders.order(stroke))
    pilot.see_results(("ink", cockpit.DONE))
    play.turn_device(is_sideways=True)
    play.wait_until(
        "words about the turn",
        lambda: any("The screen turned" in text for text in pilot.texts()),
    )
    play.pause(2)
    turned = play.take_picture("turned")
    play.check(
        "no ink any more",
        passed=ink_pictures.red_pixels_below(turned, _BELOW_BARS) == 0,
    )


@domain.scene(
    "pilot-control-taken-away",
    "Turning off Mobile control ends Pilot and the sheet says why",
    not_on_mac="mac-pilot-control-taken-away takes away control of the Mac.",
)
def _control_taken_away(play: stage.Stage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(orders.CUE)
    play.forbid_android_control()
    pilot.see_it_over("client_left")
    play.see("Pilot needs Mobile control")
    play.shoot("notice")
    play.see_microphone_free()


@domain.scene(
    "pilot-confirm-turned-display",
    "What Skydive wants to ask by a picture from before a turn is refused",
    "No card appears, and nothing is tapped",
    "He asks again by a new picture, and Do it now taps the right place",
    not_on_mac="Nobody turns a computer. mac-pilot-other-display changes its size.",
)
def _asking_after_a_turn(play: stage.Stage) -> None:
    pilot = play.pilot().open_page()
    question = orders.confirm(pilot.spot("first"), 600, "send message")
    pilot.start(
        orders.order(orders.sleep(30_000), question),
        orders.CUE,
        orders.PICTURE,
        orders.order(question),
    )
    play.wait_until("the order", lambda: bool(pilot.results()))
    play.turn_device(is_sideways=True)
    play.pause(2)
    play.turn_device(is_sideways=False)
    refused = (("sleep", cockpit.DONE), ("confirm", "failed stale_input"))
    pilot.see_results(*refused)
    pilot.see_no_question()
    pilot.see_clicks()
    pilot.cue()
    pilot.see_question()
    pilot.answer(may_go_on=True)
    pilot.see_no_question()
    pilot.see_clicks("first")


@domain.shared_scene(
    "pilot-stop",
    "Stop ends the session at once, and nothing more is tapped",
    "Bar, ink and microphone are gone",
)
def _stopping(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(
        orders.order(orders.sleep(8000), orders.move(pilot.spot("first")), orders.CLICK)
    )
    play.wait_until("the order", lambda: bool(pilot.results()))
    pilot.stop()
    pilot.see_it_over("client_left")
    play.see_microphone_free()
    play.pause(8)
    pilot.see_clicks()
    play.must_not_see("Pilot lost")
    play.shoot("over")


@domain.shared_scene(
    "pilot-user-touch",
    "A touch by the user drops what Pilot was about to do, and his ink",
    "Skydive hears it, and Pilot goes on with the next order",
)
def _touching(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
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
        ("ink", cockpit.DONE),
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
    play.check(
        "no ink any more",
        passed=ink_pictures.red_pixels(wiped, pilot.pixel("field")) == 0,
    )
    play.pause(9)
    pilot.see_clicks("second")
    pilot.cue()
    pilot.see_results(*dropped, cockpit.MOVED, cockpit.CLICKED)
    pilot.see_clicks("second", "first")


@domain.shared_scene(
    "pilot-late-text",
    "Text on its way when the user touches a field never reaches it",
    "Text chosen from a new picture reaches that same field",
)
def _typing_after_a_touch(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(
        orders.order(orders.move(pilot.spot("name"))),
        orders.CUE,
        orders.order(orders.text("late"), seen_ago=10, delay=0.1),
        orders.CUE,
        orders.PICTURE,
        orders.order(orders.text("fresh")),
    )
    pilot.see_results(cockpit.MOVED)
    play.touch(pilot.point("name"))
    pilot.cue()
    refused = ("text", "skipped user_input")
    pilot.see_results(cockpit.MOVED, refused)
    pilot.see_clicks("name")
    play.check("no typing after the touch", passed=not pilot.reports("typed"))
    play.shoot("untouched")
    pilot.cue()
    pilot.see_results(cockpit.MOVED, refused, ("text", cockpit.DONE))
    pilot.wait_for_report("typed", lambda it: it["text"] == "fresh")
    play.shoot("fresh")


@domain.shared_scene(
    "pilot-user-touch-mid-batch",
    "A touch between the steps of one order drops the steps that are left",
    "Skydive also hears which steps were done",
)
def _touching_mid_batch(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
    first = orders.move(pilot.spot("first"))
    pilot.start(orders.order(first, orders.CLICK, orders.sleep(9000), orders.CLICK))
    pilot.wait_for_report("click")
    # The system tells Pilot a little later than the page that the click is done.
    play.pause(1)
    play.touch(pilot.point("second"))
    pilot.see_results(
        cockpit.MOVED,
        cockpit.CLICKED,
        ("sleep", "skipped user_input"),
        ("click", "skipped user_input"),
    )
    play.pause(9)
    pilot.see_clicks("first", "second")


@domain.shared_scene("pilot-hang-up", "Skydive hangs up, and nothing of Pilot is left")
def _hanging_up(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(orders.CUE, orders.order(orders.HANG_UP))
    pilot.cue()
    pilot.see_it_over("client_left")
    play.see_microphone_free()
    play.must_not_see("Pilot lost")
    play.shoot("over")


@domain.shared_scene(
    "pilot-lost-by-openai",
    "When OpenAI vanishes, an open question goes and nothing is tapped",
    "The card says that Pilot lost its connection to OpenAI",
)
def _lost_by_openai(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
    pilot.ask_first(600, orders.CUE, orders.DROP)
    pilot.cue()
    pilot.see_it_over("dropped")
    play.see("Pilot lost its connection to OpenAI")
    play.shoot("notice")
    play.see_microphone_free()
    pilot.see_clicks()


@domain.shared_scene(
    "pilot-offline",
    "Offline, Pilot ends and the card says that this device lost its connection",
)
def _offline(play: shared_stage.SharedStage) -> None:
    pilot = play.pilot().open_page()
    pilot.start(orders.CUE)
    play.set_offline(is_offline=True)
    play.wait_until(
        "that Pilot's bar is gone",
        lambda: not pilot.is_on(),
        _OFFLINE_SECONDS,
    )
    play.see(f"Pilot ended because the {pilot.device} lost its connection")
    play.shoot("notice")
    play.see_microphone_free()


CHAPTER = domain.Chapter(
    "Pilot",
    (
        _tapping,
        _ordering_early,
        _typing,
        _scrolling,
        _scrolling_sideways,
        _dragging,
        _drawing,
        _confirming_in_time,
        _confirming_now,
        _cancelling,
        _asking_too_much,
        _withdrawing,
        _using_tools,
        _leaving,
        _asking_hermes,
        _turning,
        _control_taken_away,
        _asking_after_a_turn,
        _stopping,
        _touching,
        _typing_after_a_touch,
        _touching_mid_batch,
        _hanging_up,
        _lost_by_openai,
        _offline,
    ),
)
