FROM python:3.14-slim@sha256:6d1ef73b35eb9aa9e2e268517bc82e2e8ec7a74dbac397b46c70b020331084d0

ENV PYTHONUNBUFFERED=1
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONPATH=/app/src
ENV FAKE_LLM_HOST=0.0.0.0
ENV FAKE_LLM_PORT=8000

WORKDIR /app
COPY LICENSE ./
COPY src ./src

RUN useradd --no-create-home --uid 10001 fakellm

EXPOSE 8000
USER fakellm

HEALTHCHECK --interval=2s --timeout=2s --start-period=2s --retries=15 \
    CMD ["python", "-m", "apollo_fake_llm.healthcheck"]

ENTRYPOINT ["python", "-m", "apollo_fake_llm"]
