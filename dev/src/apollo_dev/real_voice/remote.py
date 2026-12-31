from __future__ import annotations

import base64
import http.client
import json
import pathlib
import re
import secrets
import signal
import ssl
import sys
import time
import urllib.parse
import zlib
from typing import IO, Any

_PRIVATE = re.compile(r"[\w.+-]+@[\w.-]+|eyJ[\w.\-]+|\b(?:user|acct|org)-\w+")
_CODE = re.compile(r"[a-z_]{1,64}")
_CLAIMS = "https://api.openai.com/auth"
_JWT_DOTS = 2
_SUCCESS = range(200, 300)
_EVENT = b"data:"
_WRITTEN_TEXT = "response.output_text.delta"
_ENDS = ("response.completed", "response.incomplete", "response.failed")
_SWITCHING_PROTOCOLS = 101
_ENDED_CALL = (404, 410)
_FORGOTTEN_CALL = 503
_FINAL_TEXT = 0x81
_MASKED = 0x80
_LENGTH_IN_2_BYTES = 126
_LENGTH_IN_8_BYTES = 127


class _NoLoginError(Exception):
    pass


class _BadAnswerError(Exception):
    pass


def main(raw_job: str) -> None:
    job = json.loads(raw_job)
    signal.alarm(job["seconds"])
    run = {
        "request": _request,
        "pilot": _request,
        "check": _request,
        "hang_up": _hang_up,
    }[job["do"]]
    try:
        answer = run(job, _login_headers(job["login_path"]))
    except _NoLoginError:
        answer = {"failure": "not signed in"}
    except (
        OSError,
        ValueError,
        http.client.HTTPException,
        zlib.error,
        _BadAnswerError,
    ) as error:
        answer = {"failure": type(error).__name__}
    sys.stdout.write(json.dumps(answer))


def _login_headers(login_path: str) -> dict[str, str]:
    login = json.loads(pathlib.Path(login_path).expanduser().read_text("utf-8"))
    provider = login.get("providers", {}).get("openai-codex", {})
    pool = login.get("credential_pool", {}).get("openai-codex", [])
    for entry in (provider.get("tokens") or {}, *pool):
        token = entry.get("access_token", "")
        claims = _claims(token) if token.count(".") == _JWT_DOTS else {}
        if claims.get("exp", 0) > time.time():
            return _headers(token, claims.get(_CLAIMS, {}))
    raise _NoLoginError


def _claims(token: str) -> dict[str, Any]:
    payload = token.split(".")[1]
    padding = "=" * (-len(payload) % 4)
    return json.loads(base64.urlsafe_b64decode(payload + padding))


def _headers(token: str, account: dict[str, str]) -> dict[str, str]:
    headers = {"Authorization": f"Bearer {token}"}
    if account_id := account.get("chatgpt_account_id", ""):
        headers["ChatGPT-Account-ID"] = account_id
    for claim in ("chatgpt_data_residency", "chatgpt_compute_residency"):
        if residency := account.get(claim, ""):
            headers.setdefault("x-openai-internal-codex-residency", residency)
    return headers


def _send(
    job: dict[str, Any], login: dict[str, str]
) -> tuple[http.client.HTTPConnection, http.client.HTTPResponse]:
    url = urllib.parse.urlsplit(job["url"])
    connection = (
        http.client.HTTPSConnection(url.netloc, context=ssl.create_default_context())
        if url.scheme == "https"
        else http.client.HTTPConnection(url.netloc)
    )
    target = f"{url.path}?{url.query}" if url.query else url.path
    connection.putrequest(job["method"], target, skip_accept_encoding=True)
    for name, value in {**job["headers"], **login}.items():
        connection.putheader(name, value)
    body = job["body"].encode()
    if body:
        connection.putheader("Content-Length", str(len(body)))
    connection.endheaders(body or None)
    return connection, connection.getresponse()


def _request(job: dict[str, Any], login: dict[str, str]) -> dict[str, Any]:
    connection, response = _send(job, login)
    body = _decoded(response.read(), response.getheader("Content-Encoding"))
    connection.close()
    if response.status in _SUCCESS and job["do"] == "pilot":
        return {"status": response.status, **_pilot_answer(body)}
    if response.status in _SUCCESS and body.startswith(b"v=0"):
        return {
            "status": response.status,
            "content_type": response.getheader("Content-Type"),
            "location": response.getheader("Location"),
            "body": body.decode(),
        }
    if response.status in _SUCCESS and job["do"] == "check":
        return {
            "status": response.status,
            "content_type": "text/event-stream",
            "location": None,
            "body": _written_text(body),
        }
    return {
        "status": response.status,
        "content_type": "application/json",
        "location": None,
        "body": _without_private_parts(body, job["keep"]),
    }


def _pilot_answer(body: bytes) -> dict[str, Any]:
    try:
        answer = json.loads(body)
        session_id = answer["session"]["id"]
        sdp = answer["transport"]["sdp"]
    except (LookupError, TypeError):
        raise _BadAnswerError from None
    if not isinstance(session_id, str) or not isinstance(sdp, str):
        raise _BadAnswerError
    if not session_id or not sdp.startswith("v=0"):
        raise _BadAnswerError
    kept = {"session": {"id": session_id}, "transport": {"sdp": sdp}}
    return {
        "content_type": "application/json",
        "location": None,
        "session_id": session_id,
        "body": json.dumps(kept),
    }


def _written_text(stream: bytes) -> str:
    events = []
    for line in stream.splitlines():
        if not line.startswith(_EVENT):
            continue
        event = json.loads(line[len(_EVENT) :])
        if event.get("type") == _WRITTEN_TEXT:
            events.append({"type": _WRITTEN_TEXT, "delta": event.get("delta")})
        elif event.get("type") in _ENDS:
            events.append({"type": event["type"]})
    return "".join(f"data: {json.dumps(event)}\n\n" for event in events)


def _decoded(body: bytes, encoding: str | None) -> bytes:
    if encoding is None:
        return body
    if encoding in {"gzip", "deflate"}:
        return zlib.decompress(body, zlib.MAX_WBITS | 32)
    raise _BadAnswerError


def _without_private_parts(body: bytes, keep: list[str]) -> str:
    try:
        answer = json.loads(body)
    except ValueError:
        return "{}"
    if not isinstance(answer, dict):
        return "{}"
    kept = {name: answer[name] for name in keep if name in answer}
    return _PRIVATE.sub("<hidden>", json.dumps(kept))


def _hang_up(job: dict[str, Any], login: dict[str, str]) -> dict[str, Any]:
    upgrade = {
        "Connection": "Upgrade",
        "Upgrade": "websocket",
        "Sec-WebSocket-Version": "13",
        "Sec-WebSocket-Key": base64.b64encode(secrets.token_bytes(16)).decode(),
    }
    connection, response = _send(job, {**upgrade, **login})
    if response.status in _ENDED_CALL:
        return {"outcome": "already over"}
    if response.status != _SWITCHING_PROTOCOLS:
        body = response.read()
        if response.status == _FORGOTTEN_CALL and not body:
            return {"outcome": "over for a while"}
        return {"refusal": f"HTTP {response.status} {_error_code(body)}"}
    connection.sock.sendall(_masked_text(b'{"type":"session.close"}'))
    while not _says_closed(response.fp):
        pass
    connection.close()
    return {"outcome": "closed"}


def _error_code(body: bytes) -> str:
    try:
        error = json.loads(body)["error"]
        code = str(error.get("code") or error.get("type"))
    except (ValueError, LookupError, TypeError, AttributeError):
        code = ""
    return code if _CODE.fullmatch(code) else "without a code"


def _masked_text(data: bytes) -> bytes:
    mask = secrets.token_bytes(4)
    masked = bytes(byte ^ mask[index % 4] for index, byte in enumerate(data))
    return bytes([_FINAL_TEXT, _MASKED | len(data)]) + mask + masked


def _says_closed(stream: IO[bytes]) -> bool:
    head = stream.read(2)
    if not head:
        raise _BadAnswerError
    length = head[1]
    if length == _LENGTH_IN_2_BYTES:
        length = int.from_bytes(stream.read(2), "big")
    elif length == _LENGTH_IN_8_BYTES:
        length = int.from_bytes(stream.read(8), "big")
    return b'"session.closed"' in stream.read(length)
