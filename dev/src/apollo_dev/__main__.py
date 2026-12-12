from __future__ import annotations

from apollo_dev.cli import app


def main() -> None:
    raise SystemExit(app.run_cli())


if __name__ == "__main__":
    main()
