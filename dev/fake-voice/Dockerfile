FROM ghcr.io/astral-sh/uv:0.14.0@sha256:63f073253f2826c7776cfd6072c08003422c4ada0ed87c7edc734ad2358f2c7f AS uv

FROM python:3.14-slim@sha256:f184ac0582d6fbb935f7398493e0e2dc0a378afb0ee0ce9fe9cf42529e419f76 AS dependencies

ENV UV_PYTHON_DOWNLOADS=never
ENV UV_LINK_MODE=copy
ENV UV_COMPILE_BYTECODE=1

WORKDIR /app
COPY --from=uv /uv /usr/local/bin/uv
COPY pyproject.toml uv.lock ./
RUN uv sync --locked --no-dev --no-install-project --no-cache

FROM python:3.14-slim@sha256:f184ac0582d6fbb935f7398493e0e2dc0a378afb0ee0ce9fe9cf42529e419f76

ENV PYTHONUNBUFFERED=1
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONPATH=/app/src
ENV PATH="/app/.venv/bin:$PATH"
ENV FAKE_VOICE_HOST=0.0.0.0
ENV FAKE_VOICE_PORT=8000
ENV FAKE_VOICE_ADVERTISED_ADDRESSES=127.0.0.1,10.0.2.2
ENV FAKE_VOICE_MEDIA_PORTS=40000-40019

WORKDIR /app
COPY LICENSE ./
COPY --from=dependencies /app/.venv ./.venv
COPY src ./src

RUN useradd --system --no-create-home --uid 10001 fakevoice

EXPOSE 8000
EXPOSE 40000-40019/udp
USER fakevoice

HEALTHCHECK --interval=2s --timeout=2s --start-period=2s --retries=15 \
    CMD ["python", "-m", "apollo_fake_voice.healthcheck"]

ENTRYPOINT ["python", "-m", "apollo_fake_voice"]
