from __future__ import annotations

import io

import qrcode

_QR_BORDER = 4


class QrcodeTerminalRenderer:
    def render_terminal(self, data: str) -> str:
        qr = qrcode.QRCode(border=_QR_BORDER)
        qr.add_data(data)
        qr.make(fit=True)
        buffer = io.StringIO()
        qr.print_ascii(out=buffer, invert=True)
        return buffer.getvalue()
