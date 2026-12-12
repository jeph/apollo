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
APOLLO_ALLOW_INSECURE_WS_ENV = "APOLLO_ALLOW_INSECURE_WS"
APOLLO_DATA_DIR_ENV = "APOLLO_DATA_DIR"
HERMES_HOME_ENV = "HERMES_HOME"

PLUGIN_DATA_SUBDIR = "plugin-data"
SECRETS_FILENAME = "secrets.json"
STATUS_FILENAME = "relay_status.json"
PAIRING_CHALLENGE_FILENAME = "pairing_challenge.json"
DATABASE_FILENAME = "apollo.db"


def plugin_version() -> str:
    return importlib_metadata.version(PLUGIN_DIST_NAME)


def non_blank(raw: str | None) -> str | None:
    if raw is None:
        return None
    trimmed = raw.strip()
    return trimmed or None


def try_parse_relay_config(
    raw_url: str | None, *, allow_insecure_ws: bool
) -> relay_domain.RelayConfig | None:
    normalized = non_blank(raw_url)
    if normalized is None:
        return None
    try:
        return relay_domain.RelayConfig(
            relay_url=normalized, allow_insecure_ws=allow_insecure_ws
        )
    except relay_domain.RelayConfigError:
        return None


@dataclasses.dataclass(frozen=True)
class PluginRuntimeConfig:
    data_dir: pathlib.Path
    relay_config: relay_domain.RelayConfig | None
    allow_insecure_ws: bool = False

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
    def database_path(self) -> pathlib.Path:
        return self.data_dir / DATABASE_FILENAME

    @property
    def relay_url(self) -> str | None:
        if self.relay_config is None:
            return None
        return self.relay_config.relay_url


def resolve_runtime_config(
    env: Mapping[str, str],
    default_hermes_home: pathlib.Path,
    *,
    default_data_dir: pathlib.Path | None = None,
) -> PluginRuntimeConfig:
    data_dir = _resolve_data_dir(
        env,
        default_hermes_home,
        default_data_dir=default_data_dir,
    )
    allow_insecure_ws = env.get(APOLLO_ALLOW_INSECURE_WS_ENV) == "1"
    relay_config = try_parse_relay_config(
        env.get(APOLLO_RELAY_URL_ENV), allow_insecure_ws=allow_insecure_ws
    )
    return PluginRuntimeConfig(
        data_dir=data_dir,
        relay_config=relay_config,
        allow_insecure_ws=allow_insecure_ws,
    )


def plugin_data_dir_under(hermes_home: pathlib.Path) -> pathlib.Path:
    return hermes_home / PLUGIN_DATA_SUBDIR / PLUGIN_NAME


def resolve_hermes_home(
    env: Mapping[str, str],
    default_hermes_home: pathlib.Path,
) -> pathlib.Path:
    hermes_home_env = non_blank(env.get(HERMES_HOME_ENV))
    if hermes_home_env is not None:
        return pathlib.Path(hermes_home_env).expanduser()
    return default_hermes_home


def _resolve_data_dir(
    env: Mapping[str, str],
    default_hermes_home: pathlib.Path,
    *,
    default_data_dir: pathlib.Path | None = None,
) -> pathlib.Path:
    explicit_dir = non_blank(env.get(APOLLO_DATA_DIR_ENV))
    if explicit_dir is not None:
        return pathlib.Path(explicit_dir).expanduser()

    if non_blank(env.get(HERMES_HOME_ENV)) is not None:
        return plugin_data_dir_under(resolve_hermes_home(env, default_hermes_home))

    if default_data_dir is not None:
        return default_data_dir

    return plugin_data_dir_under(default_hermes_home)
