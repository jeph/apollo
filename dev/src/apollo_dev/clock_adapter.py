from __future__ import annotations

import threading
import time
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Callable


class SystemClock:
    def now(self) -> float:
        return time.monotonic()

    def unix_seconds(self) -> int:
        return int(time.time())

    def sleep(self, seconds: float) -> None:
        time.sleep(seconds)

    def call_later(self, seconds: float, run: Callable[[], None]) -> threading.Timer:
        timer = threading.Timer(seconds, run)
        timer.start()
        return timer
