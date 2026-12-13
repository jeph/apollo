#!/command/with-contenv /bin/sh
# shellcheck shell=sh
set -eu

HERMES_HOME="${HERMES_HOME:-/opt/data}"
MARKER="${HERMES_HOME}/.apollo-dev-seeded"

if [ ! -f "$MARKER" ]; then
  cp /opt/apollo-dev/config.yaml "${HERMES_HOME}/config.yaml"
  touch "$MARKER"
  chown hermes:hermes "${HERMES_HOME}/config.yaml" "$MARKER" 2> /dev/null || true
fi
