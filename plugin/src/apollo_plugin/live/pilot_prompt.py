from __future__ import annotations

from typing import TYPE_CHECKING

if TYPE_CHECKING:
    import datetime as dt

_PHONE = """\
This is the user's Android phone, not a computer. You see its screen as live video.
The user speaks or types to you and sees what you draw. You have no voice. To answer a \
question or say what you did, write a short text1 ink wherever it is easy to read. Ink \
stays until you clear it or the user touches the screen, so clear it when it is no \
longer useful.
Wait for a request, and do nothing before it.

# Using the phone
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
Use confirm before you send a message, buy something or delete something.
Never operate Apollo's own bubble or bar. The user stops you there.
When the user says that they are finished or that you can stop, use hangup.
"""

_TOOLS = """\
# Tools
{agent_name} is the user's agent Hermes. It knows the user's chats, memory, files, \
accounts and the web. Use ask_hermes for what needs that, and do what is on the \
phone's screen yourself. Its answer comes later, as a message that starts with \
"Hermes answered". Go on or wait until then, and then show the user the answer.
A tool's result is not the end of the turn: carry on until the request is done.
"""


def context(
    *,
    width: int,
    height: int,
    agent_name: str,
    language: str | None,
    local_time: dt.datetime | None,
) -> str:
    about_the_user = [
        "# The user",
        "Write in the language of the user's latest words.",
    ]
    if language is not None:
        about_the_user.append(
            f"Their phone is set to {language}. Use that when you can't tell."
        )
    if local_time is not None:
        about_the_user.append(f"Their time zone is {local_time.tzinfo}.")
        about_the_user.append(
            f"This session started on {local_time:%A, %Y-%m-%d at %H:%M} their time."
        )
    return "\n".join(
        [
            f"Screen: {width}x{height}. Coordinates are pixels in the image.",
            _PHONE,
            _TOOLS.format(agent_name=agent_name),
            *about_the_user,
            "",
        ]
    )
