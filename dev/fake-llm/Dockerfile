FROM python:3.14-slim@sha256:f184ac0582d6fbb935f7398493e0e2dc0a378afb0ee0ce9fe9cf42529e419f76

ENV PYTHONUNBUFFERED=1
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONPATH=/app/src
ENV FAKE_LLM_HOST=0.0.0.0
ENV FAKE_LLM_PORT=8000
ENV FAKE_LLM_MODEL=fake-gpt

WORKDIR /app
COPY LICENSE ./
COPY src ./src

RUN useradd --system --no-create-home --uid 10001 fakellm

EXPOSE 8000
USER fakellm

HEALTHCHECK --interval=2s --timeout=2s --start-period=2s --retries=15 \
    CMD ["python", "-m", "apollo_fake_llm.healthcheck"]

ENTRYPOINT ["python", "-m", "apollo_fake_llm"]
