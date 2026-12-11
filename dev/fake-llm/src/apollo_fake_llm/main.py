from __future__ import annotations

import dataclasses
import logging
import os
import threading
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
    model_id: str


class SystemClock:
    def now_unix_seconds(self) -> int:
        return int(time.time())


class SequentialIdGenerator:
    def __init__(self) -> None:
        self._counter = 0
        self._lock = threading.Lock()

    def next_completion_id(self) -> str:
        with self._lock:
            self._counter += 1
            return f"chatcmpl-fake-{self._counter}"


def load_config(env: dict[str, str] | None = None) -> ServerConfig:
    source = os.environ if env is None else env
    host = source.get("FAKE_LLM_HOST", DEFAULT_HOST)
    port = int(source.get("FAKE_LLM_PORT", str(DEFAULT_PORT)))
    model_id = source.get("FAKE_LLM_MODEL", DEFAULT_MODEL)
    return ServerConfig(host=host, port=port, model_id=model_id)


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    config = load_config()
    engine = domain.CompletionEngine(
        clock=SystemClock(),
        id_generator=SequentialIdGenerator(),
    )
    app = http_adapter.FakeLlmApplication(engine=engine, model_id=config.model_id)
    server = http_adapter.create_server(config.host, config.port, app)
    _LOGGER.info(
        "Fake LLM listening on %s:%s (model=%s)",
        config.host,
        config.port,
        config.model_id,
    )
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
