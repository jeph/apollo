from __future__ import annotations

import argparse
import json
import pathlib
import sys
from typing import TYPE_CHECKING, Any

import pydantic

from apollo_plugin.noise import compression_dictionary
from apollo_plugin.relay import schema_export as relay_schema
from apollo_plugin.rpc import contract, jsonrpc_adapter, wire_models
from apollo_plugin.shared import atomic_file
from apollo_plugin.shared import schema as json_schema

if TYPE_CHECKING:
    from collections.abc import Sequence

DEFAULT_SCHEMA_RELATIVE_PATH = pathlib.Path("schema") / "wire_schema.json"


def build_wire_schema() -> dict[str, Any]:
    fields: dict[str, Any] = {"rpc_error_data": wire_models.RpcErrorData}
    for method in (*contract.METHODS, *contract.NOTIFICATIONS):
        fields[f"{method.name}_params"] = method.params
        fields[f"{method.name}_result"] = method.result
    for name, model in contract.EVENTS.items():
        fields[f"{name}_event_params"] = model
    root = pydantic.create_model("ApolloWireSchema", **fields)
    schema = json_schema.serialization_schema(root)
    schema["x-rpc"] = {
        "compression_dictionary": compression_dictionary.DICTIONARY.decode("ascii"),
        "methods": {
            method.name: {
                "params": method.params.__name__,
                "result": method.result.__name__,
            }
            for method in contract.METHODS
        },
        "notifications": {
            method.name: method.params.__name__ for method in contract.NOTIFICATIONS
        },
        "events": {name: model.__name__ for name, model in contract.EVENTS.items()},
        "errors": jsonrpc_adapter.error_codes(),
        "standard_errors": {
            "parse_error": jsonrpc_adapter.JSONRPC_PARSE_ERROR_CODE,
            "method_not_found": jsonrpc_adapter.JSONRPC_METHOD_NOT_FOUND_CODE,
        },
    }
    return schema


def render_wire_schema() -> str:
    return json.dumps(build_wire_schema(), indent=2, sort_keys=True) + "\n"


def _artifacts(output: pathlib.Path | None) -> dict[pathlib.Path, str]:
    if output is not None:
        return {output: render_wire_schema()}
    root = pathlib.Path(__file__).resolve().parents[4]
    return {
        root / DEFAULT_SCHEMA_RELATIVE_PATH: render_wire_schema(),
        **{root / path: text for path, text in relay_schema.artifacts().items()},
    }


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="apollo-export-schema",
        description="Export or verify both Apollo schemas and the Rust relay types.",
    )
    parser.add_argument(
        "--output",
        type=pathlib.Path,
        default=None,
        help="Only write or verify the app RPC schema at this path.",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="Exit non-zero if any generated file is missing or out of date.",
    )
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    args = _build_parser().parse_args(argv)
    stale = False
    for path, content in _artifacts(args.output).items():
        if not args.check:
            atomic_file.write_text_atomic(path, content)
        elif not path.is_file() or path.read_text(encoding="utf-8") != content:
            sys.stderr.write(f"Missing or stale generated file: {path}\n")
            stale = True
    if stale:
        sys.stderr.write("Run `apollo-export-schema` to regenerate.\n")
    return int(stale)


if __name__ == "__main__":
    raise SystemExit(main())
