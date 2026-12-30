"""Settings of the installed debug build, in the files where the app keeps them."""

from __future__ import annotations

ASSISTANT_FILE = "shared_prefs/apollo.assistant.xml"
APP_FILE = "files/datastore/FlutterSharedPreferences.preferences_pb"

OPENS_IN_LIVE = "apollo.live.opens_in_live"
QUIET_MINUTES = "apollo.live.quiet_minutes"
NEVER = -1
INTRODUCED = "apollo.live.introduced"
CONTROLS_DEVICE = "apollo.android_control.enabled"
AGENT_NAME = "apollo.agent_name"
LAST_VIEW = "view"

_ENTRY = b"\x0a"
_KEY = b"\x0a"
_VALUE = b"\x12"
_BOOLEAN = b"\x08"


def assistant_command(name: str, *, value: bool | int) -> str:
    kind = "boolean" if isinstance(value, bool) else "long"
    entry = f'<{kind} name="{name}" value="{str(value).lower()}" />'
    old = f'<{kind} name="{name}" value="[^"]*" />'
    return (
        f"[ -s {ASSISTANT_FILE} ] || {{ mkdir -p shared_prefs; "
        f"echo '<map></map>' > {ASSISTANT_FILE}; }}; "
        f"sed -i -e 's|{old}||' -e 's|</map>|{entry}</map>|' {ASSISTANT_FILE}"
    )


def forget_assistant_text_command(name: str) -> str:
    entry = f'<string name="{name}">[^<]*</string>'
    return f"[ ! -f {ASSISTANT_FILE} ] || sed -i -e 's|{entry}||' {ASSISTANT_FILE}"


def app_command(name: str, *, value: bool) -> str:
    # In a protobuf map, the last entry with the same key wins.
    octal = "".join(f"\\{byte:03o}" for byte in _entry(name, value=value))
    return f"mkdir -p files/datastore; printf '{octal}' >> {APP_FILE}"


def _entry(name: str, *, value: bool) -> bytes:
    stored = _BOOLEAN + bytes([value])
    entry = _field(_KEY, name.encode()) + _field(_VALUE, stored)
    return _field(_ENTRY, entry)


def _field(tag: bytes, content: bytes) -> bytes:
    return tag + bytes([len(content)]) + content
