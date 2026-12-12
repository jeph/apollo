from __future__ import annotations

import argparse
import json
import pathlib
import sys
from typing import TYPE_CHECKING, Any

from apollo_plugin.rpc import wire_models
from apollo_plugin.shared import atomic_file

if TYPE_CHECKING:
    from collections.abc import Sequence

DEFAULT_SCHEMA_RELATIVE_PATH = pathlib.Path("schema") / "wire_schema.json"


def build_wire_schema() -> dict[str, Any]:
    return wire_models.ApolloWireSchema.model_json_schema(mode="serialization")


def render_wire_schema() -> str:
    return json.dumps(build_wire_schema(), indent=2, sort_keys=True) + "\n"


def write_wire_schema(output_path: pathlib.Path) -> None:
    atomic_file.write_text_atomic(output_path, render_wire_schema())


def check_wire_schema(output_path: pathlib.Path) -> bool:
    if not output_path.is_file():
        return False
    return output_path.read_text(encoding="utf-8") == render_wire_schema()


def _default_output_path() -> pathlib.Path:
    repo_root = pathlib.Path(__file__).resolve().parents[4]
    return repo_root / DEFAULT_SCHEMA_RELATIVE_PATH


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="apollo-export-schema",
        description="Export or verify the Apollo JSON Schema wire contract.",
    )
    parser.add_argument(
        "--output",
        type=pathlib.Path,
        default=None,
        help="Path to write or verify the exported JSON Schema file.",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="Exit non-zero if the target schema file is missing or out of date.",
    )
    return parser


def _run_check(output_path: pathlib.Path) -> int:
    if check_wire_schema(output_path):
        return 0
    sys.stderr.write(
        f"Wire schema at {output_path} is missing or out of date. "
        "Run `apollo-export-schema` to regenerate it.\n",
    )
    return 1


def main(argv: Sequence[str] | None = None) -> int:
    args = _build_parser().parse_args(argv)
    output_path = (
        args.output if isinstance(args.output, pathlib.Path) else _default_output_path()
    )
    if args.check:
        return _run_check(output_path)

    write_wire_schema(output_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
