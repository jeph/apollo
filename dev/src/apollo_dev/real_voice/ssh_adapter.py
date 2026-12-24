from __future__ import annotations

import dataclasses
import importlib.resources
import json
import subprocess
from typing import TYPE_CHECKING, Literal

from apollo_dev.real_voice import domain, schemas

if TYPE_CHECKING:
    from collections.abc import Mapping

CALL_PATH = "/backend-api/codex/realtime/calls?intent=quicksilver&architecture=avas"
LOOK_PATH = "/backend-api/codex/responses"
ALLOWANCE_PATH = "/backend-api/wham/usage"

_IDENTITY_HEADERS = ("User-Agent", "originator")
_CALL_HEADERS = ("OpenAI-Alpha", *_IDENTITY_HEADERS)
_HTTPX_HEADERS = {
    "Accept": "*/*",
    "Accept-Encoding": "gzip, deflate",
    "Connection": "keep-alive",
}
_ALLOWANCE_FIELDS = ("plan_type", "rate_limit", "additional_rate_limits", "model_usage")
_ERROR_FIELDS = ("error", "status", "detail", "voice_limit_message")
_REMOTE_SECONDS = 15
_SSH_SECONDS = 25
_SSH_FAILED = 255


@dataclasses.dataclass(frozen=True)
class OpenAiAddresses:
    chatgpt: str = "https://chatgpt.com"
    running_calls: str = "https://api.openai.com/v1/live"


@dataclasses.dataclass(frozen=True)
class _Route:
    do: Literal["request", "look"]
    method: str
    path: str


class SshChatGpt:
    def __init__(
        self,
        host: domain.LoginHost,
        *,
        ssh: tuple[str, ...] = ("ssh",),
        addresses: OpenAiAddresses | None = None,
    ) -> None:
        self._host = host
        self._ssh = ssh
        self._addresses = addresses or OpenAiAddresses()
        remote = importlib.resources.files(__package__) / "remote.py"
        self._program = remote.read_text("utf-8")

    def start(self, request: domain.PluginRequest) -> domain.Reply:
        return self._request(
            _Route("request", "POST", CALL_PATH),
            headers=request.headers,
            body=request.body.decode(),
            keep=_ERROR_FIELDS,
        )

    def look(self, request: domain.PluginRequest) -> domain.Reply:
        return self._request(
            _Route("look", "POST", LOOK_PATH),
            headers=request.headers,
            body=request.body.decode(),
            keep=_ERROR_FIELDS,
        )

    def allowance(self, headers: Mapping[str, str]) -> domain.Reply:
        return self._request(
            _Route("request", "GET", ALLOWANCE_PATH),
            headers=_pick(headers, _IDENTITY_HEADERS),
            body="",
            keep=(*_ALLOWANCE_FIELDS, *_ERROR_FIELDS),
        )

    def hang_up(self, call: domain.StartedCall) -> domain.HangUp:
        answer = self._run(
            {
                "do": "hang_up",
                "method": "GET",
                "url": f"{self._addresses.running_calls}/{call.id}",
                "headers": _pick(call.headers, _CALL_HEADERS),
                "body": "",
            }
        )
        return schemas.parse_hang_up(answer)

    def _request(
        self,
        route: _Route,
        *,
        headers: Mapping[str, str],
        body: str,
        keep: tuple[str, ...],
    ) -> domain.Reply:
        answer = self._run(
            {
                "do": route.do,
                "method": route.method,
                "url": self._addresses.chatgpt + route.path,
                "headers": {**_HTTPX_HEADERS, **headers},
                "body": body,
                "keep": keep,
            }
        )
        return schemas.parse_reply(answer)

    def _run(self, job: Mapping[str, object]) -> str:
        raw_job = json.dumps(
            {**job, "login_path": self._host.login_path, "seconds": _REMOTE_SECONDS}
        )
        try:
            finished = subprocess.run(  # noqa: S603 -- fixed command on the chosen host
                [
                    *self._ssh,
                    "-o",
                    "BatchMode=yes",
                    "--",
                    self._host.address,
                    "/usr/bin/python3 -I -B -",
                ],
                input=f"{self._program}\nmain({raw_job!r})\n",
                capture_output=True,
                check=False,
                text=True,
                timeout=_SSH_SECONDS,
                start_new_session=True,
            )
        except subprocess.TimeoutExpired:
            msg = "The login host did not answer in time."
            raise domain.LoginHostError(msg) from None
        if finished.returncode == _SSH_FAILED:
            msg = f"SSH failed: {finished.stderr.strip()}"
            raise domain.LoginHostError(msg)
        if finished.returncode != 0:
            msg = f"The login host stopped with exit code {finished.returncode}."
            raise domain.LoginHostError(msg)
        schemas.check_failure(finished.stdout)
        return finished.stdout


def _pick(headers: Mapping[str, str], names: tuple[str, ...]) -> dict[str, str]:
    return {name: headers[name] for name in names if name in headers}
