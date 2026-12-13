FROM python:3.12-slim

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
    CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=1)" || exit 1

ENTRYPOINT ["python", "-m", "apollo_fake_llm"]
