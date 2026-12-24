from __future__ import annotations

import dataclasses
import http.client
import pathlib
import urllib.parse
from importlib import metadata as importlib_metadata
from typing import TYPE_CHECKING

from apollo_plugin.relay import domain as relay_domain

if TYPE_CHECKING:
    from collections.abc import Mapping

PLUGIN_NAME = "apollo"
PLUGIN_DIST_NAME = "apollo-plugin"

APOLLO_RELAY_URL_ENV = "APOLLO_RELAY_URL"
APOLLO_RELAY_ACCESS_ENV = "APOLLO_RELAY_PASSWORD"
APOLLO_ALLOW_INSECURE_WS_ENV = "APOLLO_ALLOW_INSECURE_WS"
APOLLO_LIVE_DEV_URL_ENV = "APOLLO_LIVE_DEV_URL"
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


class LiveConfigError(ValueError):
    pass


@dataclasses.dataclass(frozen=True)
class LiveDevAddress:
    host: str
    port: int


def _live_dev_address(env: Mapping[str, str]) -> LiveDevAddress | None:
    url = non_blank(env.get(APOLLO_LIVE_DEV_URL_ENV))
    if url is None:
        return None
    message = f"{APOLLO_LIVE_DEV_URL_ENV} must look like http://host:port"
    try:
        parsed = urllib.parse.urlsplit(url)
        port = parsed.port
    except ValueError:
        raise LiveConfigError(message) from None
    if (
        parsed.scheme != "http"
        or parsed.hostname is None
        or parsed.username is not None
        or parsed.path not in ("", "/")
        or parsed.query
        or parsed.fragment
    ):
        raise LiveConfigError(message)
    return LiveDevAddress(
        host=parsed.hostname, port=http.client.HTTP_PORT if port is None else port
    )


def _relay_limits(env: Mapping[str, str]) -> relay_domain.RelayLimits:
    overrides: dict[str, int | float] = {}
    for field in dataclasses.fields(relay_domain.RelayLimits):
        key = f"APOLLO_PLUGIN_{field.name.upper()}"
        raw = env.get(key)
        if raw is None:
            continue
        parse = int if isinstance(field.default, int) else float
        try:
            overrides[field.name] = parse(raw)
        except ValueError:
            msg = f"Invalid numeric value for {key}"
            raise relay_domain.RelayConfigError(msg) from None
    return dataclasses.replace(relay_domain.DEFAULT_LIMITS, **overrides)


@dataclasses.dataclass(frozen=True)
class PluginRuntimeConfig:
    data_dir: pathlib.Path
    raw_relay_url: dataclasses.InitVar[str | None]
    allow_insecure_ws: bool = False
    limits: relay_domain.RelayLimits = relay_domain.DEFAULT_LIMITS
    relay_password: str | None = dataclasses.field(default=None, repr=False)
    live_dev_address: LiveDevAddress | None = None
    relay_config: relay_domain.RelayConfig | None = dataclasses.field(init=False)

    def __post_init__(self, raw_relay_url: str | None) -> None:
        object.__setattr__(self, "relay_config", self._parse_relay(raw_relay_url))

    def relay_for(self, override: str | None) -> relay_domain.RelayConfig | None:
        return self.relay_config if override is None else self._parse_relay(override)

    def _parse_relay(self, raw_url: str | None) -> relay_domain.RelayConfig | None:
        url = non_blank(raw_url)
        if url is None:
            return None
        try:
            return relay_domain.RelayConfig(
                relay_url=url,
                allow_insecure_ws=self.allow_insecure_ws,
                limits=self.limits,
                relay_password=self.relay_password,
            )
        except relay_domain.RelayConfigError:
            return None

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
    return PluginRuntimeConfig(
        data_dir=data_dir,
        raw_relay_url=env.get(APOLLO_RELAY_URL_ENV),
        allow_insecure_ws=env.get(APOLLO_ALLOW_INSECURE_WS_ENV) == "1",
        limits=_relay_limits(env),
        relay_password=non_blank(env.get(APOLLO_RELAY_ACCESS_ENV)),
        live_dev_address=_live_dev_address(env),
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
