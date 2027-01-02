from __future__ import annotations

import dataclasses

from apollo_plugin.shared import device_platform

_FINGER = """\
Your mouse and keyboard work as a finger:
- A left click taps, two quick clicks double-tap, and a right click presses and holds.
- A drag swipes: hold the button, move, and release. If you sleep 700 ms before \
moving, it picks something up first.
- Scrolling moves the content by that many pixels. Then wait until the list has \
stopped before you click.
- Text goes into the focused field, so tap the field first. Ctrl+A selects all text \
in it. Enter submits.
- Escape is Android's Back. Win is the home screen. Swipe up on the home screen for \
all apps.
"""

_MOUSE = """\
You have a real mouse and keyboard:
- A click selects or presses, a double click opens files, and a right click opens a \
menu.
- A drag moves things and windows, and selects text.
- Scrolling moves what is under the pointer by that many pixels, so move there first. \
Then wait until it has stopped before you click.
- Text goes into the focused field of the window in front, so click the field first. \
Enter may submit it.
- Several windows can be open, and one can hide another. Look at which one is in front \
before you type or press a key. The first click on a window may only bring it to the \
front.
- Never click or press a key yourself to send, publish, buy or delete something, even \
if the user has just asked for it. Use computer.confirm at that place instead. It asks \
the user, and then it clicks by itself.
"""

_MAC_KEYS = """\
- With computer.scroll, a negative dy shows what is further down, and a positive dx \
shows what is further right.
- Shortcuts are the Mac's own. Command+C copies, Command+V pastes, Command+A selects \
all, Command+W closes a window and Command+Q quits an app.
- F1 to F12 are plain function keys. They don't change the volume or the brightness.
- Spotlight finds apps and files. Open apps are in the Dock.
- The menus of the app in front are at the top of the screen. The buttons that close, \
minimize and zoom a window are at its top left.
"""

_WINDOWS_KEYS = """\
- Ctrl+C copies, Ctrl+V pastes, Ctrl+A selects all.
- Win opens Start, which finds apps and files. Open apps are in the taskbar.
- The buttons that minimize, maximize and close a window are at its top right.
"""

_BANNER = """\
- A banner with "Pilot is on" and a Stop button. The user can put it anywhere."""

_APOLLO_ON_A_PHONE = f"""\
- A small round character or another bubble at the edge of the screen. A tap on it \
reaches the app behind it. The buttons and cards beside it are only for the user.
{_BANNER} A tap on it reaches the app behind it, but ink under it is hidden.
- A sheet with the user's chat with {{agent_name}}. While it is open, everything you \
try is blocked. If you need the app behind it, ask the user to close it.
- The app Apollo itself. You can't open or use it. If it is open, you can only leave \
it with Escape, Win or another app.
"""

_APOLLO_ON_A_COMPUTER = f"""\
- A small round character at the edge of the screen, with buttons and cards beside it.
{_BANNER} Ink under it is hidden.
- A panel with the user's chat with {{agent_name}}.
- Apollo's own window.
If one of them hides something you need, ask the user to move or close it.
"""

_KEYS = (
    "backspace",
    "ctrl",
    "delete",
    "down",
    "end",
    "enter",
    "escape",
    "home",
    "left",
    "right",
    "shift",
    "tab",
    "up",
    "win",
)
_COMPUTER_KEYS = ("pagedown", "pageup", "space")
_PC_KEYS = tuple(sorted((*_KEYS, *_COMPUTER_KEYS, "alt")))
_FUNCTION_KEYS = tuple(f"f{number}" for number in range(1, 13))
_MAC_KEY_NAMES = (
    *sorted({*_KEYS, *_COMPUTER_KEYS, "cmd", "fn", "option"} - {"win"}),
    *_FUNCTION_KEYS,
)
_MAC_HOTKEYS = (
    "mission_control",
    "show_desktop",
    "space_left",
    "space_right",
    "spotlight",
)
_COMPUTER_LINKS = "It opens in the user's app for such links."
_COMPUTER_READING = "Get the text on the computer's screen"


@dataclasses.dataclass(frozen=True)
class Device:
    """What Skydive is told. It knows only `macos` and `windows` as a platform."""

    name: str
    platform: str
    what_it_is: str
    takes_over: str
    hands: str
    apollo: str
    keys: tuple[str, ...]
    hotkeys: tuple[str, ...]
    opening_links: str
    reading: str


DEVICES = {
    device_platform.DevicePlatform.ANDROID: Device(
        name="phone",
        platform="windows",
        what_it_is="This is the user's Android phone, not a computer.",
        takes_over="touches the screen",
        hands=_FINGER,
        apollo=_APOLLO_ON_A_PHONE,
        keys=_KEYS,
        hotkeys=(),
        opening_links="A tel link opens the dialer without calling.",
        reading="Get the text and controls on the phone's screen as text",
    ),
    device_platform.DevicePlatform.MACOS: Device(
        name="Mac",
        platform="macos",
        what_it_is="This is the user's Mac, not a Windows computer.",
        takes_over="uses the mouse or keyboard",
        hands=_MOUSE + _MAC_KEYS,
        apollo=_APOLLO_ON_A_COMPUTER,
        keys=_MAC_KEY_NAMES,
        hotkeys=_MAC_HOTKEYS,
        opening_links=_COMPUTER_LINKS,
        reading=_COMPUTER_READING,
    ),
    device_platform.DevicePlatform.WINDOWS: Device(
        name="PC",
        platform="windows",
        what_it_is="This is the user's Windows PC.",
        takes_over="uses the mouse or keyboard",
        hands=_MOUSE + _WINDOWS_KEYS,
        apollo=_APOLLO_ON_A_COMPUTER,
        keys=_PC_KEYS,
        hotkeys=(),
        opening_links=_COMPUTER_LINKS,
        reading=_COMPUTER_READING,
    ),
}
