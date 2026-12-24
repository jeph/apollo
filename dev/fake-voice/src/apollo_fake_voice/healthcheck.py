from __future__ import annotations

import contextlib
import http.client

from apollo_fake_voice import main as server


def main() -> None:
    port = server.load_config().port
    with contextlib.closing(
        http.client.HTTPConnection("127.0.0.1", port, timeout=1)
    ) as connection:
        connection.request("GET", "/health")
        if connection.getresponse().status != http.HTTPStatus.OK:
            raise SystemExit(1)


if __name__ == "__main__":
    main()
