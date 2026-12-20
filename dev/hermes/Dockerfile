FROM nousresearch/hermes-agent:stable@sha256:9e2becbb852d515be0261ae813bffbfc5bd0389446e90e7518f93b4d58be90a0

COPY plugin/pyproject.toml plugin/LICENSE /opt/apollo-plugin/
COPY plugin/src /opt/apollo-plugin/src

COPY dev/hermes/install-plugin.sh /opt/apollo-dev/install-plugin.sh
RUN sh /opt/apollo-dev/install-plugin.sh

COPY dev/hermes/config.yaml /opt/apollo-dev/config.yaml
COPY --chmod=0755 dev/hermes/seed-config.sh /etc/cont-init.d/03-apollo-dev-seed

COPY dev/hermes/healthcheck.py /opt/apollo-dev/healthcheck.py
HEALTHCHECK --interval=1s --timeout=2s --start-period=2s --retries=30 \
    CMD ["/opt/hermes/.venv/bin/python", "/opt/apollo-dev/healthcheck.py"]
