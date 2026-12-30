FROM nousresearch/hermes-agent:stable@sha256:9f8dd7b15c93167a77a9fc0b72eca822d1ff35c322f5cdd0381c3bb18ca3d312

COPY plugin/pyproject.toml plugin/LICENSE /opt/apollo-plugin/
COPY plugin/src /opt/apollo-plugin/src

COPY dev/hermes/install-plugin.sh /opt/apollo-dev/install-plugin.sh
RUN sh /opt/apollo-dev/install-plugin.sh

COPY dev/hermes/config.yaml /opt/apollo-dev/config.yaml
COPY --chmod=0755 dev/hermes/seed-config.sh /etc/cont-init.d/03-apollo-dev-seed

COPY dev/hermes/healthcheck.py /opt/apollo-dev/healthcheck.py
HEALTHCHECK --interval=1s --timeout=2s --start-period=2s --retries=30 \
    CMD ["/opt/hermes/.venv/bin/python", "/opt/apollo-dev/healthcheck.py"]
