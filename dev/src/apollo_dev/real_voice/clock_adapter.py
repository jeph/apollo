from __future__ import annotations

import threading
import time
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Callable


class SystemClock:
    def monotonic_seconds(self) -> float:
        return time.monotonic()

    def call_later(self, seconds: float, run: Callable[[], None]) -> threading.Timer:
        timer = threading.Timer(seconds, run)
        timer.start()
        return timer
