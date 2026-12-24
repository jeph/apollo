from __future__ import annotations

import asyncio
import contextlib
import datetime as dt
import http
import json
import logging
from typing import TYPE_CHECKING

import noise.connection
import pytest
import websockets.asyncio.client
import websockets.asyncio.server
import websockets.exceptions
import websockets.http11

from apollo_plugin.credentials import crypto_adapter
from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.push import domain as push_domain
from apollo_plugin.relay import control_rpc, domain, status_store, ws_adapter

if TYPE_CHECKING:
    import pathlib
    from collections.abc import AsyncGenerator

UTC = dt.UTC


class FakeControlChannel:
    def __init__(
        self,
        incoming: list[domain.AppConnectSignal | Exception | None],
    ) -> None:
        self._queue: asyncio.Queue[domain.AppConnectSignal | Exception | None] = (
            asyncio.Queue()
        )
        for item in incoming:
            self._queue.put_nowait(item)
        self.closed = False
        self.rejections: list[tuple[str, domain.SessionRejection]] = []
        self.rejected = asyncio.Event()

    def push(self, item: domain.AppConnectSignal | Exception | None) -> None:
        self._queue.put_nowait(item)

    async def recv_signal(self) -> domain.AppConnectSignal | None:
        item = await self._queue.get()
        if isinstance(item, Exception):
            raise item
        return item

    async def request_push(self, push: push_domain.Request) -> push_domain.Result:
        if self.closed:
            msg = "control channel closed"
            raise domain.RelayTransportError(msg)
        if isinstance(push, push_domain.Push):
            return push_domain.Delivery.SENT
        return push_domain.Delivery.FAILED

    async def reject_session(
        self, session_id: str, rejection: domain.SessionRejection
    ) -> None:
        self.rejections.append((session_id, rejection))
        self.rejected.set()

    async def close(self) -> None:
        self.closed = True


class FakeDataChannel:
    def __init__(self, incoming: list[bytes | None] | None = None) -> None:
        self._queue: asyncio.Queue[bytes | None] = asyncio.Queue()
        for item in incoming or ():
            self._queue.put_nowait(item)
        self.sent_bytes: list[bytes] = []
        self.closed = False

    async def recv_bytes(self) -> bytes | None:
        return await self._queue.get()

    async def send_bytes(self, payload: bytes) -> None:
        self.sent_bytes.append(payload)

    async def close(self) -> None:
        self.closed = True


class FakeRelayTransport:
    def __init__(
        self,
        control_outcomes: list[FakeControlChannel | Exception],
        data_channels: dict[str, FakeDataChannel] | None = None,
    ) -> None:
        self._control_outcomes = list(control_outcomes)
        self._data_channels = data_channels or {}
        self.control_connections = 0
        self.data_connections: list[str] = []

    async def connect_control(self) -> FakeControlChannel:
        self.control_connections += 1
        if not self._control_outcomes:
            msg = "no more scripted control outcomes"
            raise domain.RelayTransportError(msg)
        outcome = self._control_outcomes.pop(0)
        if isinstance(outcome, Exception):
            raise outcome
        return outcome

    async def connect_data(self, session_id: str) -> FakeDataChannel:
        self.data_connections.append(session_id)
        if session_id in self._data_channels:
            return self._data_channels[session_id]
        return FakeDataChannel([None])


class RecordingStatusSink:
    def __init__(self, *, target_connected_count: int = 1) -> None:
        self.snapshots: list[domain.RelayStatusSnapshot] = []
        self._connected_count = 0
        self._target_connected_count = target_connected_count
        self.reached_target = asyncio.Event()

    def write_status(self, snapshot: domain.RelayStatusSnapshot) -> None:
        self.snapshots.append(snapshot)
        if snapshot.state == domain.ConnectionState.CONNECTED:
            self._connected_count += 1
            if self._connected_count >= self._target_connected_count:
                self.reached_target.set()


class TestRelayConfig:
    def test_should_normalize_relay_url(self) -> None:
        config = domain.RelayConfig(relay_url="  wss://relay.example.com/  ")

        assert config.relay_url == "wss://relay.example.com"

    @pytest.mark.parametrize(
        "bad_url",
        [
            "https://relay.example.com",
            "ws://relay.example.com",
            "ws://127.0.0.1:8080",
            "http://127.0.0.1:8080",
            "ws://relay.example.com?token=1",
            "wss://user:password@relay.example.com",
            "wss://relay.example.com/#secret",
            "wss://relay.example.com:65536",
            "wss://relay.example.com:invalid",
            "wss://relay.example.com:",
            "ws://:8080",
            "ws://[::1",
            "wss://bad host",
            "ws://",
            "",
        ],
    )
    def test_should_reject_invalid_relay_url(self, bad_url: str) -> None:
        with pytest.raises(domain.RelayConfigError):
            domain.RelayConfig(relay_url=bad_url)

    def test_should_keep_a_relay_path_and_ipv6_port_when_pasted(self) -> None:
        config = domain.RelayConfig(relay_url="  wss://[::1]:9443/apollo/  ")

        assert config.relay_url == "wss://[::1]:9443/apollo"

    def test_should_compute_capped_exponential_backoff_delays(self) -> None:
        config = domain.RelayConfig(
            relay_url="wss://relay.example.com",
            initial_backoff_seconds=0.5,
            max_backoff_seconds=3.0,
            backoff_multiplier=2.0,
        )

        delays = [config.backoff_delay_seconds(attempt) for attempt in (1, 2, 3, 4, 5)]

        assert delays == [0.5, 1.0, 2.0, 3.0, 3.0]
        assert config.backoff_delay_seconds(1025) == 3.0


class TestControlMessageParser:
    def test_should_parse_app_connect_notification_with_device_id(self) -> None:
        raw = json.dumps(
            {
                "jsonrpc": "2.0",
                "method": "app_connect",
                "params": {
                    "session_id": "sess-1",
                    "mailbox_id": "mb-1",
                    "device_id": "dev-1",
                },
            }
        )

        actual = control_rpc.parse_control_message(raw)

        assert actual == domain.AppConnectSignal(
            session_id="sess-1",
            mailbox_id="mb-1",
            device_id="dev-1",
        )

    def test_should_parse_app_connect_notification_with_challenge_id(self) -> None:
        raw = json.dumps(
            {
                "jsonrpc": "2.0",
                "method": "app_connect",
                "params": {
                    "session_id": "sess-2",
                    "mailbox_id": "mb-1",
                    "challenge_id": "AAECAwQFBgcICQoLDA0ODw",
                },
            }
        )

        actual = control_rpc.parse_control_message(raw)

        assert actual == domain.AppConnectSignal(
            session_id="sess-2",
            mailbox_id="mb-1",
            challenge_id="AAECAwQFBgcICQoLDA0ODw",
        )

    @pytest.mark.parametrize(
        "identity",
        [
            {},
            {"device_id": None},
            {"device_id": "  "},
            {"challenge_id": 7},
            {"device_id": "dev-1", "challenge_id": None},
            {"device_id": None, "challenge_id": "challenge"},
            {"device_id": "dev-1", "challenge_id": "AAECAwQFBgcICQoLDA0ODw"},
        ],
    )
    def test_should_reject_app_connect_without_exactly_one_identity(
        self, identity: dict[str, object]
    ) -> None:
        raw = json.dumps(
            {
                "jsonrpc": "2.0",
                "method": "app_connect",
                "params": {"session_id": "sess-3", "mailbox_id": "mb-1", **identity},
            }
        )

        with pytest.raises(control_rpc.ControlProtocolError):
            control_rpc.parse_control_message(raw)

    def test_should_accept_app_connect_extensions_without_changing_ids(self) -> None:
        raw = json.dumps(
            {
                "jsonrpc": "2.0",
                "method": "app_connect",
                "params": {
                    "session_id": " sess ",
                    "mailbox_id": "mb",
                    "device_id": "device",
                    "extension": True,
                },
            }
        )

        assert control_rpc.parse_control_message(raw) == domain.AppConnectSignal(
            session_id=" sess ", mailbox_id="mb", device_id="device"
        )

    @pytest.mark.parametrize(
        ("rejection", "reason"),
        [
            (domain.SessionRejection.UNAUTHORIZED, "unauthorized"),
            (domain.SessionRejection.BUSY, "busy"),
        ],
    )
    def test_should_encode_app_reject_as_a_notification(
        self, rejection: domain.SessionRejection, reason: str
    ) -> None:
        actual = json.loads(control_rpc.encode_reject("sess-4", rejection))

        assert actual == {
            "jsonrpc": "2.0",
            "method": "app_reject",
            "params": {"session_id": "sess-4", "reason": reason},
        }

    def test_should_ignore_unknown_notifications(self) -> None:
        other_notif = json.dumps({"jsonrpc": "2.0", "method": "other_event"})

        assert control_rpc.parse_control_message(other_notif) is None

    @pytest.mark.parametrize(
        "invalid_raw",
        [
            "{not json",
            "[" * 5000 + "]" * 5000,
            "[]",
            json.dumps({"jsonrpc": "1.0", "method": "app_connect"}),
            json.dumps({"jsonrpc": "2.0", "method": "app_connect", "params": {}}),
        ],
    )
    def test_should_reject_malformed_control_message(self, invalid_raw: str) -> None:
        with pytest.raises(control_rpc.ControlProtocolError):
            control_rpc.parse_control_message(invalid_raw)

    @pytest.mark.parametrize(
        "reply",
        [
            {"result": {"status": "failed"}},
            {"result": {"status": "unknown"}},
            {"result": {"ok": True}},
            {"result": {"authorized": 1}},
            {"result": {"grant": ""}},
            {"result": {"grant": "g" * 257}},
            {"result": {"grant": "g\n"}},
            {"result": {"grant": "clé"}},
            {"result": {"grant": "new", "status": "dead_token"}},
            {"result": {"status": "dead_token", "extra": None}},
            {"error": {"code": -32003}, "result": {"grant": "new"}},
            {"error": {"code": -32001, "message": "push disabled"}},
            {"error": {"code": -32002, "message": "busy"}},
            {
                "error": {"code": -32602, "message": "dead_token"},
                "result": {"status": "dead_token"},
            },
        ],
    )
    def test_should_preserve_grants_on_errors_and_unknown_results(
        self, reply: dict[str, object]
    ) -> None:
        raw = json.dumps({"jsonrpc": "2.0", "id": 7, **reply})

        assert control_rpc.parse_control_message(raw) == control_rpc.PushReply(
            request_id=7, result=push_domain.Delivery.FAILED
        )

    @pytest.mark.parametrize("request_id", [None, True, 1.0, "1"])
    def test_should_ignore_dead_token_replies_without_integer_ids(
        self, request_id: object
    ) -> None:
        raw = json.dumps(
            {"jsonrpc": "2.0", "id": request_id, "result": {"status": "dead_token"}}
        )

        assert control_rpc.parse_control_message(raw) is None


async def _echo_data(channel: domain.DataChannel) -> None:
    while (frame := await channel.recv_bytes()) is not None:
        await channel.send_bytes(frame)


def _admit_echo(signal: domain.AppConnectSignal) -> domain.DataSession:
    del signal
    return _echo_data


def _app_reject(session_id: str, reason: str) -> dict[str, object]:
    return {
        "jsonrpc": "2.0",
        "method": "app_reject",
        "params": {"session_id": session_id, "reason": reason},
    }


@contextlib.asynccontextmanager
async def _starting_relay(
    *, limits: domain.RelayLimits = domain.DEFAULT_LIMITS
) -> AsyncGenerator[
    tuple[
        domain.RelayClient, asyncio.Queue[websockets.asyncio.server.ServerConnection]
    ],
    None,
]:
    sockets: asyncio.Queue[websockets.asyncio.server.ServerConnection] = asyncio.Queue()

    async def accept(socket: websockets.asyncio.server.ServerConnection) -> None:
        sockets.put_nowait(socket)
        await socket.wait_closed()

    async with (
        asyncio.timeout(2),
        websockets.asyncio.server.serve(accept, "127.0.0.1", 0) as server,
    ):
        port = server.sockets[0].getsockname()[1]
        config = domain.RelayConfig(
            relay_url=f"ws://127.0.0.1:{port}",
            allow_insecure_ws=True,
            initial_backoff_seconds=0.01,
            limits=limits,
        )
        keypair = crypto_adapter.X25519KeyPairGenerator().generate()
        client = domain.RelayClient(
            config=config,
            mailbox_id=keypair.mailbox_id,
            transport=ws_adapter.WebsocketsRelayTransport(config, keypair),
            admit_session=_admit_echo,
            runtime=domain.RelayRuntime(
                status_sink=RecordingStatusSink(),
                clock=lambda: dt.datetime.now(UTC),
                sleep=asyncio.sleep,
                pid=12345,
                on_connected=lambda: None,
            ),
        )
        client.start()
        try:
            yield client, sockets
        finally:
            await client.stop()


async def _challenge(
    socket: websockets.asyncio.server.ServerConnection, channel: str, mailbox_id: str
) -> noise.connection.NoiseConnection:
    public_key = await socket.recv()
    assert isinstance(public_key, bytes)
    assert len(public_key) == 32
    assert credentials_domain.derive_mailbox_id(public_key) == mailbox_id
    proof = noise.connection.NoiseConnection.from_name(
        b"Noise_NK_25519_ChaChaPoly_SHA256"
    )
    assert isinstance(proof, noise.connection.NoiseConnection)
    proof.set_as_initiator()
    proof.set_keypair_from_public_bytes(
        noise.connection.Keypair.REMOTE_STATIC, public_key
    )
    proof.set_prologue(f"apollo-relay-v2:{channel}".encode("ascii"))
    proof.start_handshake()
    await socket.send(bytes(proof.write_message()))
    return proof


async def _verify_proof(
    socket: websockets.asyncio.server.ServerConnection,
    channel: str,
    expected: bytes,
    mailbox_id: str,
) -> None:
    assert socket.request is not None
    assert socket.request.path == f"/v2/plugin/{channel}"
    proof = await _challenge(socket, channel, mailbox_id)
    response = await socket.recv()
    assert isinstance(response, bytes)
    assert proof.read_message(response) == expected
    assert proof.handshake_finished


@contextlib.asynccontextmanager
async def _connected_relay(
    *, limits: domain.RelayLimits = domain.DEFAULT_LIMITS
) -> AsyncGenerator[
    tuple[
        domain.RelayClient, asyncio.Queue[websockets.asyncio.server.ServerConnection]
    ],
    None,
]:
    async with _starting_relay(limits=limits) as (client, sockets):
        control = await sockets.get()
        await _verify_proof(control, "control", b"", client.status().mailbox_id)
        assert client.status().state == domain.ConnectionState.CONNECTING
        await control.send("ok")
        assert await client.wait_connected(wait_seconds=1)
        sockets.put_nowait(control)
        yield client, sockets


def _app_connect(client: domain.RelayClient, session_id: str) -> str:
    return json.dumps(
        {
            "jsonrpc": "2.0",
            "method": "app_connect",
            "params": {
                "mailbox_id": client.status().mailbox_id,
                "session_id": session_id,
                "device_id": "sample-device",
            },
        }
    )


class TestRelayProof:
    def test_should_reject_binary_data_ack_and_keep_control_connected(self) -> None:
        async def run() -> None:
            async with _connected_relay() as (client, sockets):
                control = await sockets.get()
                mailbox_id = client.status().mailbox_id
                await control.send(_app_connect(client, "pending"))
                data = await sockets.get()
                await _verify_proof(data, "data", b"pending", mailbox_id)
                await data.send(b"ok")
                with pytest.raises(websockets.exceptions.ConnectionClosedError):
                    await data.recv()
                assert data.close_code == 1008
                assert client.active_session_ids() == frozenset()
                assert client.status().state == domain.ConnectionState.CONNECTED

        asyncio.run(run())

    @pytest.mark.parametrize("challenge", ["ok", b"short", bytes(48)])
    def test_should_reject_invalid_challenges_and_retry(
        self, challenge: str | bytes
    ) -> None:
        async def run() -> None:
            async with _starting_relay() as (client, sockets):
                control = await sockets.get()
                await control.recv()
                await control.send(challenge)
                with pytest.raises(websockets.exceptions.ConnectionClosedError):
                    await control.recv()
                assert control.close_code == 1008
                retry = await sockets.get()
                await _verify_proof(retry, "control", b"", client.status().mailbox_id)
                assert client.status().state == domain.ConnectionState.RECONNECTING
                await retry.send("ok")
                assert await client.wait_connected(wait_seconds=1)

        asyncio.run(run())

    def test_should_reject_data_challenge_on_control(self) -> None:
        async def run() -> None:
            async with _starting_relay() as (client, sockets):
                control = await sockets.get()
                await _challenge(control, "data", client.status().mailbox_id)
                with pytest.raises(websockets.exceptions.ConnectionClosedError):
                    await control.recv()
                assert control.close_code == 1008
                assert client.status().connected_at is None

        asyncio.run(run())

    @pytest.mark.parametrize("ack", [b"ok", "OK", "{}"])
    def test_should_reject_invalid_ack_before_using_control(
        self, ack: bytes | str
    ) -> None:
        async def run() -> None:
            async with _starting_relay() as (client, sockets):
                control = await sockets.get()
                await _verify_proof(control, "control", b"", client.status().mailbox_id)
                await control.send(ack)
                await control.wait_closed()
                assert control.close_code == 1008
                assert client.status().connected_at is None

        asyncio.run(run())

    def test_should_time_out_waiting_for_ack_and_accept_a_new_proof(self) -> None:
        async def run() -> None:
            limits = domain.RelayLimits(proof_timeout_seconds=0.2)
            async with _starting_relay(limits=limits) as (client, sockets):
                control = await sockets.get()
                await _verify_proof(control, "control", b"", client.status().mailbox_id)
                await control.wait_closed()
                assert control.close_code == 1008
                assert client.status().connected_at is None

                retry = await sockets.get()
                await _verify_proof(retry, "control", b"", client.status().mailbox_id)
                await retry.send("ok")
                assert await client.wait_connected(wait_seconds=1)

        asyncio.run(run())


_FIRST_DEVICE = "sample-device"
_SECOND_DEVICE = "second-device"
_FID = "c1234567890123456789-_"
_REQUEST_ID = "r" * 42 + "A"
_CHALLENGE = "x" * 42 + "8"
_PUSH = push_domain.Push(
    device_id=_FIRST_DEVICE,
    grant="first-grant",
    conversation_id="conv-a",
    kind=push_domain.Kind.QUESTION_TIMEOUT,
    preview=None,
)


class TestRelayPush:
    def test_should_send_inbox_card_id_with_the_encrypted_preview(self) -> None:
        card = push_domain.Push(
            _FIRST_DEVICE,
            "first-grant",
            "inbox",
            push_domain.Kind.INBOX,
            "ciphertext",
            15,
        )

        assert json.loads(control_rpc.encode_push(9, card)) == {
            "jsonrpc": "2.0",
            "method": "push",
            "id": 9,
            "params": {
                "device_id": "sample-device",
                "grant": "first-grant",
                "conversation_id": "inbox",
                "kind": "inbox",
                "message_id": 15,
                "preview": "ciphertext",
            },
        }

    def test_should_send_read_progress_without_preview_or_message_text(self) -> None:
        read = push_domain.Push(
            device_id=_FIRST_DEVICE,
            grant="first-grant",
            conversation_id="thread",
            kind=push_domain.Kind.READ,
            preview=None,
            message_id=2**63 - 1,
        )

        assert json.loads(control_rpc.encode_push(8, read)) == {
            "jsonrpc": "2.0",
            "method": "push",
            "id": 8,
            "params": {
                "device_id": "sample-device",
                "grant": "first-grant",
                "conversation_id": "thread",
                "kind": "read",
                "message_id": 2**63 - 1,
            },
        }

    @pytest.mark.parametrize("previous", [None, "previous-grant"])
    def test_should_correlate_authorization_and_delivery_on_one_control_channel(
        self, previous: str | None, caplog: pytest.LogCaptureFixture
    ) -> None:
        caplog.set_level(logging.DEBUG, logger="websockets.client")

        async def run() -> None:
            async with _connected_relay() as (client, sockets):
                control = await sockets.get()
                begin = push_domain.BeginPush(
                    _FIRST_DEVICE, _FID, _REQUEST_ID, previous
                )
                proof = push_domain.ConfirmPush(
                    _SECOND_DEVICE, _FID, _REQUEST_ID, _CHALLENGE
                )
                started = asyncio.create_task(client.begin_push(begin))
                first = json.loads(await control.recv())
                sent = asyncio.create_task(client.send_push(_PUSH))
                second = json.loads(await control.recv())
                confirmed = asyncio.create_task(client.confirm_push(proof))
                third = json.loads(await control.recv())
                assert first == {
                    "jsonrpc": "2.0",
                    "id": first["id"],
                    "method": "begin_push",
                    "params": {
                        "device_id": _FIRST_DEVICE,
                        "fid": _FID,
                        "request_id": _REQUEST_ID,
                        "grant": previous,
                    },
                }
                assert third == {
                    "jsonrpc": "2.0",
                    "id": third["id"],
                    "method": "confirm_push",
                    "params": {
                        "device_id": _SECOND_DEVICE,
                        "fid": _FID,
                        "request_id": _REQUEST_ID,
                        "challenge": _CHALLENGE,
                    },
                }
                await _send_reply(control, third["id"], {"grant": "issued-grant"})
                await _send_result(control, second["id"], "sent")
                authorized = previous is not None
                await _send_reply(control, first["id"], {"authorized": authorized})
                assert await asyncio.gather(started, sent, confirmed) == [
                    authorized,
                    push_domain.Delivery.SENT,
                    "issued-grant",
                ]

        asyncio.run(run())
        for secret in (_FID, _REQUEST_ID, _CHALLENGE, "issued-grant", "previous-grant"):
            assert secret not in caplog.text

    def test_should_reject_a_grant_or_status_for_the_wrong_request_type(self) -> None:
        async def run() -> None:
            async with _connected_relay() as (client, sockets):
                control = await sockets.get()
                proof = push_domain.ConfirmPush(
                    _FIRST_DEVICE, _FID, _REQUEST_ID, _CHALLENGE
                )
                confirmed = asyncio.create_task(client.confirm_push(proof))
                first = json.loads(await control.recv())
                sent = asyncio.create_task(client.send_push(_PUSH))
                second = json.loads(await control.recv())
                await _send_result(control, first["id"], "dead_token")
                await _send_reply(control, second["id"], {"grant": "issued-grant"})
                assert await confirmed is None
                assert await sent == push_domain.Delivery.FAILED

        asyncio.run(run())

    def test_should_reject_overflow_without_queuing_or_losing_the_next_push(
        self,
    ) -> None:
        async def run() -> None:
            limits = domain.RelayLimits(max_pending_pushes=1)
            async with _connected_relay(limits=limits) as (client, sockets):
                control = await sockets.get()
                pending = asyncio.create_task(client.send_push(_PUSH))
                request = json.loads(await control.recv())

                assert await client.send_push(_PUSH) == push_domain.Delivery.FAILED
                await _send_result(control, request["id"], "sent")
                assert await pending == push_domain.Delivery.SENT

                await _check_push(client, control)

        asyncio.run(run())

    def test_should_route_reversed_replies_while_accepting_app_connections(
        self, caplog: pytest.LogCaptureFixture
    ) -> None:
        caplog.set_level(logging.DEBUG, logger="websockets.client")
        reply = push_domain.Push(
            device_id=_SECOND_DEVICE,
            grant="second-grant",
            conversation_id="conv-b",
            kind=push_domain.Kind.REPLY,
            preview='réponse "你好"',
            message_id=42,
        )

        async def run() -> None:
            async with _connected_relay() as (client, sockets):
                control = await sockets.get()
                first = asyncio.create_task(client.send_push(_PUSH))
                request = json.loads(await control.recv())
                second = asyncio.create_task(client.send_push(reply))
                other = json.loads(await control.recv())
                assert request == {
                    "jsonrpc": "2.0",
                    "method": "push",
                    "id": request["id"],
                    "params": {
                        "device_id": "sample-device",
                        "grant": "first-grant",
                        "conversation_id": "conv-a",
                        "kind": "question_timeout",
                    },
                }
                assert other == {
                    "jsonrpc": "2.0",
                    "method": "push",
                    "id": other["id"],
                    "params": {
                        "device_id": "second-device",
                        "grant": "second-grant",
                        "conversation_id": "conv-b",
                        "kind": "reply",
                        "preview": 'réponse "你好"',
                        "message_id": 42,
                    },
                }
                assert request["id"] < other["id"]

                await _send_result(control, other["id"], "dead_token")
                await control.send(_app_connect(client, "sess-1"))
                await _send_result(control, request["id"], "sent")

                assert await asyncio.gather(first, second) == [
                    push_domain.Delivery.SENT,
                    push_domain.Delivery.UNREGISTERED,
                ]
                data = await sockets.get()
                await _verify_proof(data, "data", b"sess-1", client.status().mailbox_id)
                assert client.active_session_ids() == frozenset()
                await data.send("ok")
                await data.send(b"first app frame")
                assert await data.recv() == b"first app frame"
                assert client.active_session_ids() == {"sess-1"}
                assert client.status().mailbox_id not in caplog.text
                assert "sess-1" not in caplog.text

        asyncio.run(run())
        assert _FIRST_DEVICE not in caplog.text
        assert _SECOND_DEVICE not in caplog.text
        assert "réponse" not in caplog.text

    @pytest.mark.parametrize("code", [1000, 4409])
    def test_should_fail_all_pending_pushes_when_disconnected_or_replaced(
        self, code: int
    ) -> None:
        async def run() -> None:
            async with _connected_relay() as (client, sockets):
                control = await sockets.get()
                first = asyncio.create_task(client.send_push(_PUSH))
                second = asyncio.create_task(client.send_push(_PUSH))
                await control.recv()
                await control.recv()

                await control.close(code=code)

                assert await asyncio.gather(first, second) == [
                    push_domain.Delivery.FAILED,
                    push_domain.Delivery.FAILED,
                ]

        asyncio.run(run())

    def test_should_ignore_a_late_dead_token_after_cancellation(self) -> None:
        async def run() -> None:
            async with _connected_relay() as (client, sockets):
                control = await sockets.get()
                cancelled = asyncio.create_task(client.send_push(_PUSH))
                old_id = json.loads(await control.recv())["id"]
                cancelled.cancel()
                with pytest.raises(asyncio.CancelledError):
                    await cancelled

                live = asyncio.create_task(client.send_push(_PUSH))
                new_id = json.loads(await control.recv())["id"]
                await _send_result(control, old_id, "dead_token")
                await _send_result(control, new_id, "sent")

                assert await live == push_domain.Delivery.SENT

        asyncio.run(run())

    def test_should_fail_if_the_relay_never_replies(self) -> None:
        async def run() -> None:
            limits = domain.RelayLimits(push_timeout_seconds=0.01)
            async with _connected_relay(limits=limits) as (client, _):
                assert await client.send_push(_PUSH) == push_domain.Delivery.FAILED

        asyncio.run(run())

    def test_should_fail_pending_and_new_pushes_when_stopped(self) -> None:
        async def run() -> None:
            async with _connected_relay() as (client, sockets):
                control = await sockets.get()
                pending = asyncio.create_task(client.send_push(_PUSH))
                await control.recv()

                await client.stop()

                assert await pending == push_domain.Delivery.FAILED
                assert await client.send_push(_PUSH) == push_domain.Delivery.FAILED

        asyncio.run(run())


async def _send_result(
    control: websockets.asyncio.server.ServerConnection, request_id: int, status: str
) -> None:
    await _send_reply(control, request_id, {"status": status})


async def _send_reply(
    control: websockets.asyncio.server.ServerConnection,
    request_id: int,
    result: dict[str, object],
) -> None:
    await control.send(
        json.dumps({"jsonrpc": "2.0", "id": request_id, "result": result})
    )


async def _check_push(
    client: domain.RelayClient, control: websockets.asyncio.server.ServerConnection
) -> None:
    pending = asyncio.create_task(client.send_push(_PUSH))
    request = json.loads(await control.recv())
    await _send_result(control, request["id"], "sent")
    assert await pending == push_domain.Delivery.SENT


class TestWebsocketLimits:
    def test_should_abort_a_stalled_data_write(self) -> None:
        async def accept(socket: websockets.asyncio.server.ServerConnection) -> None:
            await socket.wait_closed()

        async def run() -> None:
            async with (
                asyncio.timeout(1),
                websockets.asyncio.server.serve(accept, "127.0.0.1", 0) as server,
            ):
                port = server.sockets[0].getsockname()[1]
                async with websockets.asyncio.client.connect(
                    f"ws://127.0.0.1:{port}"
                ) as connection:
                    channel = ws_adapter.WebsocketsDataConnection(
                        connection, domain.RelayLimits(write_timeout_seconds=0.01)
                    )
                    connection.pause_writing()

                    with pytest.raises(
                        domain.RelayTransportError, match="TimeoutError"
                    ):
                        await channel.send_bytes(b"frame")

                    await connection.wait_closed()
                    assert connection.close_code == 1006

        asyncio.run(run())

    def test_should_drop_an_unresponsive_control_but_keep_an_idle_data_socket(
        self,
    ) -> None:
        async def run() -> None:
            limits = domain.RelayLimits(
                ping_interval_seconds=0.03,
                read_timeout_seconds=0.15,
                close_timeout_seconds=0.05,
            )
            async with _connected_relay(limits=limits) as (client, sockets):
                control = await sockets.get()
                mailbox_id = client.status().mailbox_id
                await control.send(_app_connect(client, "idle"))
                data = await sockets.get()
                await _verify_proof(data, "data", b"idle", mailbox_id)
                await data.send("ok")
                await data.send(b"connected")
                assert await data.recv() == b"connected"

                control.transport.pause_reading()
                try:
                    retry = await sockets.get()
                finally:
                    control.transport.resume_reading()
                await _verify_proof(retry, "control", b"", mailbox_id)
                await retry.send("ok")
                assert await client.wait_connected(wait_seconds=1)

                await data.send(b"still here")
                assert await data.recv() == b"still here"
                assert client.active_session_ids() == {"idle"}

        asyncio.run(run())

    def test_should_keep_control_usable_after_an_oversized_data_frame(self) -> None:
        async def run() -> None:
            async with _connected_relay() as (client, sockets):
                control = await sockets.get()
                await control.send(_app_connect(client, "attachment"))
                data = await sockets.get()
                await _verify_proof(
                    data, "data", b"attachment", client.status().mailbox_id
                )
                await data.send("ok")
                full_frame = bytes(noise_domain.NOISE_MAX_MESSAGE_BYTES)
                await data.send(full_frame)
                assert await data.recv() == full_frame

                await data.send(full_frame + b"!")
                await data.wait_closed()

                assert data.close_code == 1009
                await _check_push(client, control)

        asyncio.run(run())


class TestRelayClient:
    def test_should_count_pending_proofs_across_reconnects_without_blocking_pushes(
        self,
    ) -> None:
        async def run() -> None:
            limits = domain.RelayLimits(max_data_sessions=1)
            async with _connected_relay(limits=limits) as (client, sockets):
                control = await sockets.get()
                mailbox_id = client.status().mailbox_id
                await control.send(_app_connect(client, "pending"))
                await control.send(_app_connect(client, "overflow"))
                pending = await sockets.get()
                await _verify_proof(pending, "data", b"pending", mailbox_id)
                assert json.loads(await control.recv()) == _app_reject(
                    "overflow", "busy"
                )
                await control.close()
                retry = await sockets.get()
                await _verify_proof(retry, "control", b"", mailbox_id)
                await retry.send("ok")
                assert await client.wait_connected(wait_seconds=1)

                await retry.send(_app_connect(client, "still-full"))
                assert json.loads(await retry.recv()) == _app_reject(
                    "still-full", "busy"
                )
                await _check_push(client, retry)
                await pending.send("ok")
                await pending.send(b"authenticated")
                assert await pending.recv() == b"authenticated"
                assert client.active_session_ids() == {"pending"}
                await pending.close()
                await _check_push(client, retry)

                await retry.send(_app_connect(client, "next"))
                recovered = await sockets.get()
                await _verify_proof(recovered, "data", b"next", mailbox_id)
                await recovered.send("ok")
                await recovered.send(b"recovered")
                assert await recovered.recv() == b"recovered"

        asyncio.run(run())

    def test_should_hold_the_slot_until_a_stalled_close_times_out(self) -> None:
        async def run() -> None:
            closing = asyncio.Event()
            released = asyncio.Event()
            recovered = asyncio.Event()

            class StalledClose(FakeDataChannel):
                async def close(self) -> None:
                    closing.set()
                    try:
                        await asyncio.Event().wait()
                    finally:
                        released.set()

            def admit(signal: domain.AppConnectSignal) -> domain.DataSession:
                async def session(channel: domain.DataChannel) -> None:
                    del channel
                    if signal.session_id == "retry":
                        recovered.set()

                return session

            control = FakeControlChannel([domain.AppConnectSignal("first", "mail")])
            transport = FakeRelayTransport([control], {"first": StalledClose()})
            client = domain.RelayClient(
                config=domain.RelayConfig(
                    "wss://relay.test",
                    limits=domain.RelayLimits(
                        max_data_sessions=1, close_timeout_seconds=0.02
                    ),
                ),
                mailbox_id="mail",
                transport=transport,
                admit_session=admit,
                runtime=domain.RelayRuntime(
                    status_sink=RecordingStatusSink(),
                    clock=lambda: dt.datetime.now(UTC),
                    sleep=asyncio.sleep,
                    pid=12345,
                    on_connected=lambda: None,
                ),
            )
            client.start()
            try:
                async with asyncio.timeout(1):
                    await closing.wait()
                    control.push(domain.AppConnectSignal("overflow", "mail"))
                    await released.wait()
                    control.push(domain.AppConnectSignal("retry", "mail"))
                    await recovered.wait()
                assert transport.data_connections == ["first", "retry"]
                assert control.rejections == [
                    ("overflow", domain.SessionRejection.BUSY)
                ]
                assert client.status().state == domain.ConnectionState.CONNECTED
            finally:
                await client.stop()

        asyncio.run(run())

    def test_should_reconnect_with_exponential_backoff_after_failures(self) -> None:
        async def run() -> None:
            config = domain.RelayConfig(
                relay_url="wss://relay.test:8080",
                initial_backoff_seconds=0.5,
                max_backoff_seconds=4.0,
                backoff_multiplier=2.0,
            )
            first_ctrl = FakeControlChannel(
                [domain.RelayConnectionReplacedError("replaced")]
            )
            second_ctrl = FakeControlChannel([])
            transport = FakeRelayTransport(
                control_outcomes=[
                    domain.RelayTransportError("dial refused"),
                    domain.RelayTransportError("still refused"),
                    first_ctrl,
                    second_ctrl,
                ],
            )
            recorded_delays: list[float] = []

            async def fake_sleep(delay: float) -> None:
                recorded_delays.append(delay)
                await asyncio.sleep(0)

            sink = RecordingStatusSink(target_connected_count=2)
            fixed_now = dt.datetime(2026, 12, 11, 18, 0, tzinfo=UTC)
            client = domain.RelayClient(
                config=config,
                mailbox_id="mb-backoff",
                transport=transport,
                admit_session=lambda _signal: domain.drain_data_session,
                runtime=domain.RelayRuntime(
                    status_sink=sink,
                    clock=lambda: fixed_now,
                    sleep=fake_sleep,
                    pid=12345,
                    on_connected=lambda: None,
                ),
            )

            client.start()
            await asyncio.wait_for(sink.reached_target.wait(), timeout=2.0)

            assert recorded_delays == [0.5, 1.0, 0.5]
            assert transport.control_connections == 4
            assert client.status().state == domain.ConnectionState.CONNECTED

            await client.stop()
            assert client.status().state == domain.ConnectionState.DISCONNECTED
            assert second_ctrl.closed is True

        asyncio.run(run())

    def test_should_spawn_data_channel_for_matching_mailbox_and_ignore_mismatched(
        self,
    ) -> None:
        async def run() -> None:
            config = domain.RelayConfig(relay_url="wss://relay.test:8080")
            mailbox_id = "mb-alpha"
            data_channel = FakeDataChannel([b"\x01\x02hello", None])
            control_channel = FakeControlChannel([])
            transport = FakeRelayTransport(
                control_outcomes=[control_channel],
                data_channels={"sess-42": data_channel},
            )

            handled_signals: list[domain.AppConnectSignal] = []
            received_payloads: list[bytes] = []
            session_done = asyncio.Event()

            async def reply_once(channel: domain.DataChannel) -> None:
                frame = await channel.recv_bytes()
                if frame is not None:
                    received_payloads.append(frame)
                    await channel.send_bytes(b"reply:" + frame)
                session_done.set()

            def admit(signal: domain.AppConnectSignal) -> domain.DataSession:
                handled_signals.append(signal)
                return reply_once

            sink = RecordingStatusSink(target_connected_count=1)
            fixed_now = dt.datetime(2026, 12, 11, 18, 0, tzinfo=UTC)
            client = domain.RelayClient(
                config=config,
                mailbox_id=mailbox_id,
                transport=transport,
                admit_session=admit,
                runtime=domain.RelayRuntime(
                    status_sink=sink,
                    clock=lambda: fixed_now,
                    sleep=asyncio.sleep,
                    pid=12345,
                    on_connected=lambda: None,
                ),
            )

            client.start()
            await asyncio.wait_for(sink.reached_target.wait(), timeout=2.0)

            control_channel.push(
                domain.AppConnectSignal(
                    session_id="wrong-mb-sess",
                    mailbox_id="other-mailbox",
                    device_id=None,
                )
            )
            control_channel.push(
                domain.AppConnectSignal(
                    session_id="sess-42",
                    mailbox_id=mailbox_id,
                    device_id="iphone-1",
                )
            )

            await asyncio.wait_for(session_done.wait(), timeout=2.0)
            await asyncio.sleep(0.01)

            assert handled_signals == [
                domain.AppConnectSignal(
                    session_id="sess-42",
                    mailbox_id=mailbox_id,
                    device_id="iphone-1",
                )
            ]
            assert transport.data_connections == ["sess-42"]
            assert received_payloads == [b"\x01\x02hello"]
            assert data_channel.sent_bytes == [b"reply:\x01\x02hello"]
            assert data_channel.closed is True
            assert client.active_session_ids() == frozenset()

            await client.stop()

        asyncio.run(run())

    @pytest.mark.parametrize(
        ("credentials_readable", "rejection"),
        [
            (True, domain.SessionRejection.UNAUTHORIZED),
            (False, domain.SessionRejection.BUSY),
        ],
    )
    def test_should_only_call_an_app_unauthorized_when_credentials_are_readable(
        self, *, credentials_readable: bool, rejection: domain.SessionRejection
    ) -> None:
        async def run() -> None:
            admitted = asyncio.Event()

            async def serve(channel: domain.DataChannel) -> None:
                del channel
                admitted.set()

            def admit(signal: domain.AppConnectSignal) -> domain.DataSession | None:
                if signal.device_id == "paired-phone":
                    return serve
                if credentials_readable:
                    return None
                raise domain.SessionAdmissionUnavailableError

            control = FakeControlChannel(
                [domain.AppConnectSignal("stranger", "mail", challenge_id="guess")]
            )
            transport = FakeRelayTransport([control])
            client = domain.RelayClient(
                config=domain.RelayConfig(
                    "wss://relay.test", limits=domain.RelayLimits(max_data_sessions=1)
                ),
                mailbox_id="mail",
                transport=transport,
                admit_session=admit,
                runtime=domain.RelayRuntime(
                    status_sink=RecordingStatusSink(),
                    clock=lambda: dt.datetime.now(UTC),
                    sleep=asyncio.sleep,
                    pid=12345,
                    on_connected=lambda: None,
                ),
            )
            client.start()
            try:
                async with asyncio.timeout(1):
                    await control.rejected.wait()
                    control.push(
                        domain.AppConnectSignal("phone", "mail", "paired-phone")
                    )
                    await admitted.wait()
                assert control.rejections == [("stranger", rejection)]
                assert transport.data_connections == ["phone"]
            finally:
                await client.stop()

        asyncio.run(run())


class TestRelayPassword:
    @pytest.mark.parametrize(
        ("password", "expected"),
        [(None, None), ("pässword 🔑", "cMOkc3N3b3JkIPCflJE")],
    )
    def test_should_send_the_password_on_both_channels_and_report_a_refusal(
        self, password: str | None, expected: str | None
    ) -> None:
        async def run() -> None:
            received: list[tuple[str, str | None]] = []

            def refuse(
                connection: websockets.asyncio.server.ServerConnection,
                request: websockets.http11.Request,
            ) -> websockets.http11.Response:
                received.append(
                    (request.path, request.headers.get("Apollo-Relay-Password"))
                )
                return connection.respond(http.HTTPStatus.UNAUTHORIZED, "")

            async def unreachable(
                socket: websockets.asyncio.server.ServerConnection,
            ) -> None:
                pytest.fail(f"unexpected connection: {socket}")

            async with websockets.asyncio.server.serve(
                unreachable, "127.0.0.1", 0, process_request=refuse
            ) as server:
                port = server.sockets[0].getsockname()[1]
                transport = ws_adapter.WebsocketsRelayTransport(
                    domain.RelayConfig(
                        f"ws://127.0.0.1:{port}",
                        relay_password=password,
                        allow_insecure_ws=True,
                    ),
                    crypto_adapter.X25519KeyPairGenerator().generate(),
                )
                with pytest.raises(domain.RelayPasswordRejectedError):
                    await transport.connect_control()
                with pytest.raises(domain.RelayPasswordRejectedError):
                    await transport.connect_data("session")

            assert received == [
                ("/v2/plugin/control", expected),
                ("/v2/plugin/data", expected),
            ]

        asyncio.run(run())


class TestFileStatusStore:
    def test_should_write_and_read_live_status_snapshot(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        store = status_store.FileStatusStore(
            tmp_path / "relay_status.json",
            is_pid_alive=lambda pid: pid == 999,
        )
        snapshot = domain.RelayStatusSnapshot(
            state=domain.ConnectionState.CONNECTED,
            relay_url="ws://relay:8080",
            mailbox_id="mb-live",
            active_sessions=2,
            reconnect_attempts=0,
            pid=999,
            updated_at=dt.datetime(2026, 12, 11, 20, 0, tzinfo=UTC),
            connected_at=dt.datetime(2026, 12, 11, 19, 55, tzinfo=UTC),
        )

        store.write_status(snapshot)
        loaded, alive = store.read_status()

        assert alive is True
        assert loaded == snapshot

    def test_should_mark_stale_connected_snapshot_disconnected_when_pid_is_dead(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        store = status_store.FileStatusStore(
            tmp_path / "relay_status.json",
            is_pid_alive=lambda _pid: False,
        )
        snapshot = domain.RelayStatusSnapshot(
            state=domain.ConnectionState.CONNECTED,
            relay_url="ws://relay:8080",
            mailbox_id="mb-stale",
            active_sessions=3,
            reconnect_attempts=0,
            pid=99999,
            updated_at=dt.datetime(2026, 12, 11, 20, 0, tzinfo=UTC),
            connected_at=dt.datetime(2026, 12, 11, 19, 55, tzinfo=UTC),
        )

        store.write_status(snapshot)
        loaded, alive = store.read_status()

        assert alive is False
        assert loaded is not None
        assert loaded.state == domain.ConnectionState.DISCONNECTED
        assert loaded.active_sessions == 0
        assert loaded.connected_at is None
