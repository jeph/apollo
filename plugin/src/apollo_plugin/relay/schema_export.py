from __future__ import annotations

import json
import pathlib
from typing import Any, TypeAlias

from apollo_plugin.relay import wire_models as wire
from apollo_plugin.shared import schema as json_schema

_Schema: TypeAlias = dict[str, Any]


def artifacts() -> dict[pathlib.Path, str]:
    schema = json_schema.serialization_schema(wire.RelaySchema)
    schema["$defs"]["ErrorCode"]["x-names"] = [code.name for code in wire.ErrorCode]
    return {
        pathlib.Path("schema/relay_schema.json"): json.dumps(
            schema, indent=2, sort_keys=True
        )
        + "\n",
        pathlib.Path("relay/src/mailbox/wire.rs"): _rust(schema["$defs"]),
    }


def _rust(definitions: _Schema) -> str:
    blocks = [
        f"// {json_schema.GENERATED_NOTICE}",
        (
            "use serde::de::IntoDeserializer;\n"
            "use serde::{Deserialize, Deserializer, Serialize};"
        ),
        f'pub(super) const JSONRPC_VERSION: &str = "{wire.Version.JSONRPC}";',
        "\n".join(
            f'pub(super) const METHOD_{method.name}: &str = "{method.value}";'
            for method in wire.Method
        ),
        "\n".join(
            f"pub(super) const ERROR_CODE_{code.name}: i64 = {code.value};"
            for code in wire.ErrorCode
        ),
        (
            "fn string_enum<'de, D: Deserializer<'de>, T: Deserialize<'de>>"
            "(input: D) -> Result<T, D::Error> {\n"
            "    T::deserialize(String::deserialize(input)?.into_deserializer())\n"
            "}"
        ),
    ]
    for name, model in definitions.items():
        if model.get("type") == "string" and "enum" in model:
            blocks.append(_rust_enum(name, model["enum"]))
        elif name.endswith(("Params", "Result")):
            blocks.append(_rust_payload(name, model, definitions))
    return "\n\n".join(blocks) + "\n"


def _rust_enum(name: str, values: list[str]) -> str:
    lines = ["#[derive(Deserialize, Serialize)]", f"pub(super) enum {name} {{"]
    for value in values:
        lines.append(f'    #[serde(rename = "{value}")]')
        lines.append(f"    {_variant(value)},")
    return "\n".join([*lines, "}"])


def _variant(value: str) -> str:
    return "".join(word.capitalize() for word in value.split("_"))


def _ref(field: _Schema) -> str:
    return str(field["$ref"]).removeprefix("#/$defs/")


def _rust_payload(name: str, model: _Schema, definitions: _Schema) -> str:
    if "anyOf" in model:
        lines = [
            "#[derive(Serialize)]",
            "#[serde(untagged)]",
            f"pub(super) enum {name}<'a> {{",
        ]
        for variant in model["anyOf"]:
            target = _ref(variant)
            lines.append(f"    {target} {{")
            for key, field in definitions[target]["properties"].items():
                lines.append(f"        {key}: {_rust_type(field, borrowed=True)},")
            lines.append("    },")
        return "\n".join([*lines, "}"])

    outbound = name.endswith("Result")
    derive = "Serialize" if outbound else "Deserialize"
    lines = [f"#[derive({derive})]"]
    if not outbound and model.get("additionalProperties") is False:
        lines.append("#[serde(deny_unknown_fields)]")
    fields = {
        key: _rust_type(field, borrowed=outbound)
        for key, field in model["properties"].items()
    }
    lifetime = "<'a>" if "&'a str" in fields.values() else ""
    lines.append(f"pub(super) struct {name}{lifetime} {{")
    for key, rust_type in fields.items():
        if not outbound and "$ref" in model["properties"][key]:
            lines.append('    #[serde(deserialize_with = "string_enum")]')
        lines.append(f"    pub(super) {key}: {rust_type},")
    return "\n".join([*lines, "}"])


def _rust_type(field: _Schema, *, borrowed: bool) -> str:
    if "$ref" in field:
        return _ref(field)
    if "anyOf" in field:
        inner, null = field["anyOf"]
        if null["type"] != "null":
            msg = f"Expected a nullable field, got {field}"
            raise ValueError(msg)
        return f"Option<{_rust_type(inner, borrowed=borrowed)}>"
    return {
        "string": "&'a str" if borrowed else "String",
        "boolean": "bool",
        "integer": "i64",
    }[field["type"]]
