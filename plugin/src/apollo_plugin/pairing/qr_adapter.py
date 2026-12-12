from __future__ import annotations

import io

import qrcode

DEFAULT_QR_BORDER = 4


class QrcodeTerminalRenderer:
    def __init__(self, *, border: int = DEFAULT_QR_BORDER) -> None:
        self._border = border

    def render_terminal(self, data: str) -> str:
        qr = qrcode.QRCode(border=self._border)
        qr.add_data(data)
        qr.make(fit=True)
        buffer = io.StringIO()
        qr.print_ascii(out=buffer, invert=True)
        return buffer.getvalue()
