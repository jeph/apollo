from __future__ import annotations

import asyncio
import dataclasses
import datetime as dt
import json
from typing import TYPE_CHECKING, Any

import jsonrpcclient

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import event_broadcaster, rpc_adapter, sqlalchemy_store
from apollo_plugin.credentials import crypto_adapter
from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.noise import noiseprotocol_adapter
from apollo_plugin.pairing import domain as pairing_domain
from apollo_plugin.pairing import file_store as pairing_file_store
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import jsonrpc_adapter, session_handler, wire_models
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib

_FIXED_TIME = dt.datetime(2026, 12, 11, 18, 0, tzinfo=dt.UTC)
_PHONE_A_PSK = bytes([0x11] * 32)
_PHONE_B_PSK = bytes([0x22] * 32)


class _MemoryDataChannel:
    def __init__(
        self,
        inbound: asyncio.Queue[bytes | None],
        outbound: asyncio.Queue[bytes | None],
    ) -> None:
        self._inbound = inbound
        self._outbound = outbound
        self.closed = False

    async def recv_bytes(self) -> bytes | None:
        return await self._inbound.get()

    async def send_bytes(self, payload: bytes) -> None:
        await self._outbound.put(payload)

    async def close(self) -> None:
        if not self.closed:
            self.closed = True
            await self._outbound.put(None)


def _make_channel_pair() -> tuple[_MemoryDataChannel, _MemoryDataChannel]:
    a_to_b: asyncio.Queue[bytes | None] = asyncio.Queue()
    b_to_a: asyncio.Queue[bytes | None] = asyncio.Queue()
    return (
        _MemoryDataChannel(inbound=b_to_a, outbound=a_to_b),
        _MemoryDataChannel(inbound=a_to_b, outbound=b_to_a),
    )


class _InMemorySecretsRepo:
    def __init__(self, bundle: credentials_domain.SecretsBundle) -> None:
        self._bundle: credentials_domain.SecretsBundle | None = bundle

    def load(self) -> credentials_domain.SecretsBundle | None:
        return self._bundle

    def save(self, bundle: credentials_domain.SecretsBundle) -> None:
        self._bundle = bundle


class _StubDispatcher:
    def __init__(self, *, fail_unavailable: bool = False) -> None:
        self.fail_unavailable = fail_unavailable
        self.messages: list[chat_domain.InboundChatMessage] = []

    async def dispatch_message(
        self,
        message: chat_domain.InboundChatMessage,
    ) -> None:
        if self.fail_unavailable:
            raise chat_domain.GatewayUnavailableError
        self.messages.append(message)


class _EmptyTranscriptReader:
    async def find_recent_messages(
        self,
        conversation_id: str,
        *,
        limit: int = chat_domain.DEFAULT_TRANSCRIPT_LOOKUP_LIMIT,
    ) -> tuple[chat_domain.PersistedMessage, ...]:
        del conversation_id, limit
        return ()


@dataclasses.dataclass
class _RpcHarness:
    keypair: credentials_domain.KeyPair
    pairing_psk: bytes
    dispatcher: _StubDispatcher
    dedup_store: sqlalchemy_store.SqlAlchemyClientMessageDedupStore
    handler: session_handler.NoiseRpcSessionHandler


def _build_rpc_harness(tmp_path: pathlib.Path) -> _RpcHarness:
    keypair = crypto_adapter.X25519KeyPairGenerator().generate()
    repo = _InMemorySecretsRepo(
        credentials_domain.SecretsBundle(
            keypair=keypair,
            devices=(
                credentials_domain.PairedDevice(
                    device_id="phone-a",
                    name="Phone A",
                    shared_secret=_PHONE_A_PSK,
                    preview_key=bytes([0xA1] * 32),
                    paired_at=_FIXED_TIME,
                    last_seen_at=_FIXED_TIME,
                ),
                credentials_domain.PairedDevice(
                    device_id="phone-b",
                    name="Phone B",
                    shared_secret=_PHONE_B_PSK,
                    preview_key=bytes([0xB2] * 32),
                    paired_at=_FIXED_TIME,
                    last_seen_at=_FIXED_TIME,
                ),
            ),
        ),
    )
    secrets_service = credentials_domain.SecretsService(
        repository=repo,
        key_generator=crypto_adapter.X25519KeyPairGenerator(),
        clock=lambda: _FIXED_TIME,
    )
    pairing_service = pairing_domain.PairingService(
        secrets_service=secrets_service,
        token_store=pairing_file_store.FilePairingTokenStore(tmp_path / "pairing.json"),
        clock=lambda: _FIXED_TIME,
        random_bytes=pairing_file_store.SecretsRandomBytesGenerator(),
        relay_url_resolver=lambda: "wss://relay.example.com",
    )
    pairing_session = pairing_service.create_pairing_session()
    dedup_store = sqlalchemy_store.SqlAlchemyClientMessageDedupStore(
        sqlalchemy_db.create_sqlite_engine(tmp_path / "apollo.db"),
    )
    hub = event_broadcaster.SessionEventHub()
    dispatcher = _StubDispatcher()
    chat_service = chat_domain.ChatService(
        dedup_store=dedup_store,
        dispatcher=dispatcher,
        event_publisher=event_broadcaster.RpcChatEventPublisher(hub),
        transcript_reader=_EmptyTranscriptReader(),
        clock=lambda: _FIXED_TIME,
    )

    def _build_server(
        context: rpc_domain.RpcSessionContext,
    ) -> rpc_domain.RpcSessionServer:
        send_handler: rpc_domain.SendHandler | None = None
        observer: rpc_domain.SessionEventObserver | None = None
        if context.authenticated_device is not None:
            send_handler = rpc_adapter.ChatRpcSendAdapter(
                chat_service=chat_service,
                sender=chat_domain.AuthenticatedSender(
                    device_id=context.authenticated_device.device_id,
                    device_name=context.authenticated_device.device_name,
                ),
            )
            observer = hub
        rpc_service = rpc_domain.CoreRpcService(
            plugin_version="0.1.0",
            pair_handler=context.pair_handler,
            send_handler=send_handler,
        )
        return jsonrpc_adapter.JsonRpcNoiseServer(
            jsonrpc_adapter.build_rpc_methods(rpc_service),
            event_observer=observer,
        )

    handler = session_handler.NoiseRpcSessionHandler(
        secrets_provider=secrets_service,
        cipher_factory=noiseprotocol_adapter.NoiseProtocolCipherFactory(),
        rpc_server_factory=_build_server,
        pairing_challenge_provider=pairing_service,
    )
    return _RpcHarness(
        keypair=keypair,
        pairing_psk=pairing_session.payload.pairing_secret,
        dispatcher=dispatcher,
        dedup_store=dedup_store,
        handler=handler,
    )


async def _recv_json(
    channel: noise_domain.NoiseEncryptedChannel,
) -> dict[str, Any]:
    raw = await channel.recv_message()
    assert raw is not None
    parsed: dict[str, Any] = json.loads(raw.decode("utf-8"))
    return parsed


async def _connect_client(
    harness: _RpcHarness,
    *,
    psk: bytes,
    device_id: str | None,
    session_id: str,
) -> tuple[noise_domain.NoiseEncryptedChannel, asyncio.Task[None]]:
    init_transport, resp_transport = _make_channel_pair()
    server_task = asyncio.create_task(
        harness.handler(
            relay_domain.AppConnectSignal(
                session_id=session_id,
                mailbox_id=harness.keypair.mailbox_id,
                device_id=device_id,
            ),
            resp_transport,
        ),
    )
    cipher = noiseprotocol_adapter.NoiseProtocolCipherFactory().create(
        noise_domain.NoiseHandshakeConfig(
            role=noise_domain.NoiseRole.INITIATOR,
            psk=psk,
            remote_static_public_key=harness.keypair.public_key,
        ),
    )
    client_channel, _ = await noise_domain.perform_initiator_handshake(
        init_transport,
        cipher,
    )
    return client_channel, server_task


class TestChatRpcOverNoise:
    def test_should_send_message_deduplicate_and_broadcast_to_paired_devices(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            ch_a, task_a = await _connect_client(
                harness,
                psk=_PHONE_A_PSK,
                device_id="phone-a",
                session_id="sess-a",
            )
            ch_b, task_b = await _connect_client(
                harness,
                psk=_PHONE_B_PSK,
                device_id="phone-b",
                session_id="sess-b",
            )
            try:
                send_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_SEND,
                    params={
                        "conversation_id": "conv-1",
                        "client_message_id": "msg-1",
                        "text": "Hello from Phone A",
                    },
                    id=1,
                )
                await ch_a.send_message(send_req.encode("utf-8"))

                frames_a = [await _recv_json(ch_a), await _recv_json(ch_a)]
                reply_a = next(frame for frame in frames_a if "result" in frame)
                event_a = next(
                    frame for frame in frames_a if frame.get("method") == "message"
                )
                event_b = await _recv_json(ch_b)

                assert reply_a["result"] == {
                    "conversation_id": "conv-1",
                    "client_message_id": "msg-1",
                    "deduplicated": False,
                }
                assert event_a["params"]["content"] == "Hello from Phone A"
                assert event_b == event_a

                retry_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_SEND,
                    params={
                        "conversation_id": "conv-1",
                        "client_message_id": "msg-1",
                        "text": "Hello from Phone A",
                    },
                    id=2,
                )
                await ch_a.send_message(retry_req.encode("utf-8"))
                retry_reply = await _recv_json(ch_a)
                assert retry_reply["result"] == {
                    "conversation_id": "conv-1",
                    "client_message_id": "msg-1",
                    "deduplicated": True,
                }
                assert len(harness.dispatcher.messages) == 1
            finally:
                await ch_a.close()
                await ch_b.close()
                await asyncio.gather(task_a, task_b)
                harness.dedup_store.close()

        asyncio.run(_scenario())

    def test_should_reject_unpaired_invalid_and_unavailable_send_calls(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            ch_unpaired, task_unpaired = await _connect_client(
                harness,
                psk=harness.pairing_psk,
                device_id=None,
                session_id="sess-unpaired",
            )
            ch_paired, task_paired = await _connect_client(
                harness,
                psk=_PHONE_A_PSK,
                device_id="phone-a",
                session_id="sess-paired",
            )
            try:
                unpaired_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_SEND,
                    params={
                        "conversation_id": "conv-1",
                        "client_message_id": "msg-unauth",
                        "text": "Should be rejected",
                    },
                    id=1,
                )
                await ch_unpaired.send_message(unpaired_req.encode("utf-8"))
                unpaired_reply = await _recv_json(ch_unpaired)
                assert (
                    unpaired_reply["error"]["code"]
                    == jsonrpc_adapter.ERROR_CODE_UNAUTHORIZED
                )
                assert (
                    unpaired_reply["error"]["data"]["reason"]
                    == wire_models.REASON_UNAUTHORIZED
                )

                bad_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_SEND,
                    params={
                        "conversation_id": "inbox",
                        "client_message_id": "msg-2",
                        "text": "Cannot target inbox",
                    },
                    id=2,
                )
                await ch_paired.send_message(bad_req.encode("utf-8"))
                bad_reply = await _recv_json(ch_paired)
                assert (
                    bad_reply["error"]["code"]
                    == jsonrpc_adapter.JSONRPC_INVALID_PARAMS_CODE
                )

                harness.dispatcher.fail_unavailable = True
                unavail_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_SEND,
                    params={
                        "conversation_id": "conv-1",
                        "client_message_id": "msg-3",
                        "text": "While offline",
                    },
                    id=3,
                )
                await ch_paired.send_message(unavail_req.encode("utf-8"))
                unavail_reply = await _recv_json(ch_paired)
                assert (
                    unavail_reply["error"]["code"]
                    == jsonrpc_adapter.ERROR_CODE_GATEWAY_UNAVAILABLE
                )
                assert (
                    unavail_reply["error"]["data"]["reason"]
                    == wire_models.REASON_GATEWAY_UNAVAILABLE
                )
            finally:
                await ch_unpaired.close()
                await ch_paired.close()
                await asyncio.gather(task_unpaired, task_paired)
                harness.dedup_store.close()

        asyncio.run(_scenario())
