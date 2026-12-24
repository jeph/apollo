from __future__ import annotations

import pytest

from apollo_plugin.screen import jpeg

_START = b"\xff\xd8"
_JFIF = b"\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00"
_TABLE_WITH_MARKER_BYTES = b"\xff\xdb\x00\x06\xff\xc0\x00\x11"
_HUFFMAN_TABLE = b"\xff\xc4\x00\x07\x00\x01\x02\x03\x04"
_FRAME = b"\x00\x0b\x08\x06\x20\x02\xc2\x01\x01\x11\x00"
_BASELINE = b"\xff\xc0" + _FRAME
_PROGRESSIVE = b"\xff\xc2" + _FRAME


class TestReadSize:
    @pytest.mark.parametrize(
        "data",
        [
            pytest.param(_START + _JFIF + _BASELINE, id="baseline"),
            pytest.param(_START + _JFIF + _PROGRESSIVE, id="progressive"),
            pytest.param(
                _START + _TABLE_WITH_MARKER_BYTES + _HUFFMAN_TABLE + _BASELINE,
                id="tables before the frame",
            ),
            pytest.param(_START + b"\xff\xff\xff" + _BASELINE, id="fill bytes"),
        ],
    )
    def test_should_read_width_and_height_from_the_frame_header(
        self, data: bytes
    ) -> None:
        assert jpeg.read_size(data) == jpeg.Size(width=706, height=1568)

    @pytest.mark.parametrize(
        "data",
        [
            pytest.param(b"", id="empty"),
            pytest.param(_START, id="only a start"),
            pytest.param(_START + _JFIF[:6], id="cut inside a segment"),
            pytest.param((_START + _BASELINE)[:-7], id="cut inside the size"),
            pytest.param(_START + _JFIF + b"noise" + _BASELINE, id="garbage"),
            pytest.param(
                _START + b"\xff\xc0\x00\x0b\x08\x00\x00\x02\xc2", id="height left open"
            ),
        ],
    )
    def test_should_not_guess_the_size_of_a_broken_picture(self, data: bytes) -> None:
        assert jpeg.read_size(data) is None
