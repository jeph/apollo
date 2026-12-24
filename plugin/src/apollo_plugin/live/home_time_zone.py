from __future__ import annotations

import importlib
import pathlib

_HOST_ZONE = pathlib.Path("/etc/localtime")


def read_home_time_zone(host_zone: pathlib.Path = _HOST_ZONE) -> str | None:
    setting = importlib.import_module("hermes_time").get_timezone()
    name = (
        str(host_zone.resolve()).partition("/zoneinfo/")[2]
        if setting is None
        else str(setting.key)
    )
    region, _, place = name.partition("/")
    return name if place and region != "Etc" else None
