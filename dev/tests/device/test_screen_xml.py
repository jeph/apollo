from __future__ import annotations

import pytest

from apollo_dev.device import domain, screen_xml


def _dump(*nodes: str) -> bytes:
    body = "".join(nodes)
    return (
        "<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>"
        f'<hierarchy rotation="0">{body}</hierarchy>'
        "UI hierchary dumped to: /dev/tty\n"
    ).encode()


class TestParse:
    def test_should_read_labels_and_centers(self) -> None:
        dump = _dump(
            '<node text="" content-desc="Trip &amp; plans &#128674;&#10;2 unread" '
            'enabled="true" bounds="[0,100][200,300]">'
            '<node text="Reply" hint="Message" enabled="true" '
            'bounds="[10,110][30,130]" /></node>'
        )

        assert screen_xml.parse(dump) == (
            domain.Element(("Trip & plans 🚢\n2 unread",), domain.Point(100, 200)),
            domain.Element(("Reply", "Message"), domain.Point(20, 120)),
        )

    def test_should_read_every_window_of_the_screen(self) -> None:
        windows = "".join(
            '<window type="TYPE_SYSTEM"><hierarchy rotation="0">'
            f'<node text="{label}" enabled="true" bounds="[0,0][20,20]" />'
            "</hierarchy></window>"
            for label in ("Apollo Live, listening", "Search")
        )
        displays = f'<displays><display id="0">{windows}</display></displays>'
        dump = f"<?xml version='1.0' ?>{displays}UI hierchary dumped\n"

        assert screen_xml.parse(dump.encode()) == (
            domain.Element(("Apollo Live, listening",), domain.Point(10, 10)),
            domain.Element(("Search",), domain.Point(10, 10)),
        )

    @pytest.mark.parametrize(
        "node",
        [
            '<node text="Send" enabled="false" bounds="[0,0][20,20]" />',
            '<node text="Send" enabled="true" bounds="[0,0][0,0]" />',
            '<node text="" enabled="true" bounds="[0,0][20,20]" />',
        ],
        ids=["disabled", "without a size", "without a label"],
    )
    def test_should_leave_out_what_cannot_be_tapped(self, node: str) -> None:
        assert screen_xml.parse(_dump(node)) == ()

    @pytest.mark.parametrize(
        ("dump", "reason"),
        [
            (b"ERROR: could not get idle state.\n", "could not get idle state"),
            (b"Killed \n", "Killed"),
            (b"", "it returned nothing"),
            (b"<?xml version='1.0' ?><hierarchy><node</hierarchy>", "broken screen"),
        ],
    )
    def test_should_say_why_a_screen_could_not_be_read(
        self, dump: bytes, reason: str
    ) -> None:
        with pytest.raises(domain.ScreenUnreadableError, match=reason):
            screen_xml.parse(dump)
