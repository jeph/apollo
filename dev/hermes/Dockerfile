FROM nousresearch/hermes-agent:stable

COPY plugin/pyproject.toml plugin/LICENSE /opt/apollo-plugin/
COPY plugin/src /opt/apollo-plugin/src

RUN set -eu; \
    uv_bin="$(find /opt/hermes/tools -maxdepth 2 -name uv -type f | head -n 1)"; \
    "$uv_bin" pip install --python /opt/hermes/.venv/bin/python -e /opt/apollo-plugin

COPY dev/hermes/config.yaml /opt/apollo-dev/config.yaml
COPY --chmod=0755 dev/hermes/seed-config.sh /etc/cont-init.d/03-apollo-dev-seed

HEALTHCHECK --interval=1s --timeout=2s --start-period=2s --retries=30 \
    CMD /opt/hermes/.venv/bin/python -c "import json, os, sys; data = json.load(open('/opt/data/gateway_state.json')); pid = data.get('pid'); ok = data.get('gateway_state') in ('running', 'degraded') and isinstance(pid, int); os.kill(pid, 0) if ok else sys.exit(1)" || exit 1
