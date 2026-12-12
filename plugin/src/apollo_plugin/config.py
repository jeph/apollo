from __future__ import annotations

import dataclasses
import pathlib
from importlib import metadata as importlib_metadata
from typing import TYPE_CHECKING

from apollo_plugin.relay import domain as relay_domain

if TYPE_CHECKING:
    from collections.abc import Mapping

PLUGIN_NAME = "apollo"
PLUGIN_DIST_NAME = "apollo-plugin"

APOLLO_RELAY_URL_ENV = "APOLLO_RELAY_URL"
APOLLO_DATA_DIR_ENV = "APOLLO_DATA_DIR"
HERMES_HOME_ENV = "HERMES_HOME"

PLUGIN_DATA_SUBDIR = "plugin-data"
SECRETS_FILENAME = "secrets.json"
STATUS_FILENAME = "relay_status.json"
PAIRING_CHALLENGE_FILENAME = "pairing_challenge.json"


def plugin_version() -> str:
    return importlib_metadata.version(PLUGIN_DIST_NAME)


def non_blank(raw: str | None) -> str | None:
    if raw is None:
        return None
    trimmed = raw.strip()
    return trimmed or None


def try_parse_relay_config(raw_url: str | None) -> relay_domain.RelayConfig | None:
    normalized = non_blank(raw_url)
    if normalized is None:
        return None
    try:
        return relay_domain.RelayConfig(relay_url=normalized)
    except relay_domain.RelayConfigError:
        return None


@dataclasses.dataclass(frozen=True)
class PluginRuntimeConfig:
    data_dir: pathlib.Path
    relay_config: relay_domain.RelayConfig | None

    @property
    def secrets_path(self) -> pathlib.Path:
        return self.data_dir / SECRETS_FILENAME

    @property
    def status_path(self) -> pathlib.Path:
        return self.data_dir / STATUS_FILENAME

    @property
    def pairing_challenge_path(self) -> pathlib.Path:
        return self.data_dir / PAIRING_CHALLENGE_FILENAME

    @property
    def relay_url(self) -> str | None:
        if self.relay_config is None:
            return None
        return self.relay_config.relay_url


def resolve_runtime_config(
    env: Mapping[str, str],
    default_hermes_home: pathlib.Path,
) -> PluginRuntimeConfig:
    data_dir = _resolve_data_dir(env, default_hermes_home)
    raw_relay_url = non_blank(env.get(APOLLO_RELAY_URL_ENV))
    relay_config = (
        relay_domain.RelayConfig(relay_url=raw_relay_url)
        if raw_relay_url is not None
        else None
    )
    return PluginRuntimeConfig(data_dir=data_dir, relay_config=relay_config)


def _resolve_data_dir(
    env: Mapping[str, str],
    default_hermes_home: pathlib.Path,
) -> pathlib.Path:
    explicit_dir = non_blank(env.get(APOLLO_DATA_DIR_ENV))
    if explicit_dir is not None:
        return pathlib.Path(explicit_dir).expanduser()

    configured_home = non_blank(env.get(HERMES_HOME_ENV))
    hermes_home = (
        pathlib.Path(configured_home).expanduser()
        if configured_home is not None
        else default_hermes_home
    )
    return hermes_home / PLUGIN_DATA_SUBDIR / PLUGIN_NAME
