from __future__ import annotations

import concurrent.futures
import dataclasses
import importlib
from collections.abc import Mapping
from typing import TYPE_CHECKING, Self, TypeVar

import pydantic
from pydantic import json_schema

from apollo_plugin import config as plugin_config

if TYPE_CHECKING:
    from collections.abc import Callable

    from pydantic_core import core_schema

TOOLSET = plugin_config.PLUGIN_NAME
_INTERRUPT_POLL_SECONDS = 0.1
_ResultT = TypeVar("_ResultT")


class ArgumentsError(ValueError):
    pass


class Arguments(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(
        extra="forbid",
        frozen=True,
        hide_input_in_errors=True,
        coerce_numbers_to_str=True,
    )

    @classmethod
    def parse(cls, raw: object) -> Self:
        given = raw if isinstance(raw, Mapping) else {}
        try:
            return cls.model_validate(
                {name: value for name, value in given.items() if value is not None}
            )
        except pydantic.ValidationError as exc:
            problems = (
                f"{'.'.join(map(str, error['loc']))}: {error['msg']}"
                for error in exc.errors()
            )
            raise ArgumentsError("; ".join(problems)) from exc


class _CompactSchema(json_schema.GenerateJsonSchema):
    def nullable_schema(
        self, schema: core_schema.NullableSchema
    ) -> json_schema.JsonSchemaValue:
        return self.generate_inner(schema["schema"])

    def default_schema(
        self, schema: core_schema.WithDefaultSchema
    ) -> json_schema.JsonSchemaValue:
        if schema.get("default"):
            return super().default_schema(schema)
        return self.generate_inner(schema["schema"])


def tool_schema(
    name: str, description: str, arguments: type[Arguments]
) -> dict[str, object]:
    schema = arguments.model_json_schema(schema_generator=_CompactSchema)
    parameters: dict[str, object] = {
        "type": "object",
        "properties": {
            field: {key: value for key, value in described.items() if key != "title"}
            for field, described in schema["properties"].items()
        },
    }
    if "required" in schema:
        parameters["required"] = schema["required"]
    return {"name": name, "description": description, "parameters": parameters}


def hermes_function(module: str, name: str) -> Callable[..., object]:
    function: Callable[..., object] = getattr(importlib.import_module(module), name)
    return function


def apollo_conversation(session_env: Callable[[str], str | None]) -> str | None:
    platform = session_env("HERMES_SESSION_PLATFORM")
    if platform is None or platform.lower() != plugin_config.PLUGIN_NAME:
        return None
    return session_env("HERMES_SESSION_CHAT_ID")


@dataclasses.dataclass(frozen=True)
class HermesTurn:
    session_env: Callable[[str], str | None]
    is_interrupted: Callable[[], bool]

    def apollo_conversation(self) -> str | None:
        return apollo_conversation(self.session_env)

    def wait(self, pending: concurrent.futures.Future[_ResultT]) -> _ResultT | None:
        while not self.is_interrupted():
            if concurrent.futures.wait((pending,), _INTERRUPT_POLL_SECONDS).done:
                return pending.result()
        return None if pending.cancel() else pending.result()


def hermes_turn(session_env: Callable[[str], str | None]) -> HermesTurn:
    return HermesTurn(
        session_env=session_env,
        is_interrupted=lambda: bool(
            hermes_function("tools.context", "is_interrupted")()
        ),
    )
