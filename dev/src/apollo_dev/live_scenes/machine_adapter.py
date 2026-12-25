from __future__ import annotations

import os


class LocalMachine:
    def load(self) -> float:
        return os.getloadavg()[0]
