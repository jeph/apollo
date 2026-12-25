from __future__ import annotations

import functools
import importlib
import pathlib
import re
import zoneinfo

_HOST_ZONE = pathlib.Path("/etc/localtime")
_LANGUAGE = re.compile(r"(?!und\b)[a-z]{2,3}(-[A-Z][a-z]{3})?(-([A-Z]{2}|[0-9]{3}))?")


def known_language(tag: str | None) -> str | None:
    return tag if tag is not None and _LANGUAGE.fullmatch(tag) else None


def known_time_zone(name: str | None) -> str | None:
    if name is None or name not in _time_zones():
        return None
    region, _, place = name.partition("/")
    return name if place and region != "Etc" else None


def read_home_time_zone(host_zone: pathlib.Path = _HOST_ZONE) -> str | None:
    setting = importlib.import_module("hermes_time").get_timezone()
    if setting is not None:
        return known_time_zone(str(setting.key))
    return known_time_zone(str(host_zone.resolve()).partition("/zoneinfo/")[2])


@functools.cache
def _time_zones() -> frozenset[str]:
    return frozenset(zoneinfo.available_timezones())
