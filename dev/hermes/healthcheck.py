from __future__ import annotations

import json
import os
import pathlib


def main() -> None:
    path = pathlib.Path("/opt/data/gateway_state.json")
    state = json.loads(path.read_text(encoding="utf-8"))
    if state.get("gateway_state") not in ("running", "degraded"):
        raise SystemExit(1)
    pid = state.get("pid")
    if not isinstance(pid, int) or isinstance(pid, bool) or pid <= 0:
        raise SystemExit(1)
    os.kill(pid, 0)


if __name__ == "__main__":
    main()
