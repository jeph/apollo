#!/bin/sh
set -eu

uv_bin=$(find /opt/hermes/tools -maxdepth 2 -name uv -type f -print -quit)
"$uv_bin" pip install --python /opt/hermes/.venv/bin/python -e /opt/apollo-plugin
