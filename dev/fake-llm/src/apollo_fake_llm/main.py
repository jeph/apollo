from __future__ import annotations

import dataclasses
import logging
import os
import time

from apollo_fake_llm.completions import domain, http_adapter

DEFAULT_HOST = "127.0.0.1"
DEFAULT_PORT = 8000
DEFAULT_MODEL = "fake-gpt"

_LOGGER = logging.getLogger(__name__)


@dataclasses.dataclass(frozen=True)
class ServerConfig:
    host: str
    port: int


def load_config() -> ServerConfig:
    host = os.environ.get("FAKE_LLM_HOST", DEFAULT_HOST)
    port = int(os.environ.get("FAKE_LLM_PORT", str(DEFAULT_PORT)))
    return ServerConfig(host=host, port=port)


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    config = load_config()
    engine = domain.CompletionEngine(now_unix_seconds=lambda: int(time.time()))
    app = http_adapter.FakeLlmApplication(engine=engine, model_id=DEFAULT_MODEL)
    server = http_adapter.create_server(config.host, config.port, app)
    _LOGGER.info(
        "Fake LLM listening on %s:%s (model=%s)",
        config.host,
        config.port,
        DEFAULT_MODEL,
    )
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
