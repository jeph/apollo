from __future__ import annotations

import asyncio
import dataclasses
import datetime as dt
import hashlib
from typing import TYPE_CHECKING, Any

import jsonrpcclient
import pytest
from tests.chat import stubs

from apollo_plugin.chat import (
    activity,
    attachment_store,
    attachments,
    conversations,
    event_broadcaster,
    history,
    message_store,
    rpc_adapter,
    search,
    search_index,
    sqlalchemy_store,
    sync_adapter,
)
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.credentials import crypto_adapter, file_store
from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.inbox import domain as inbox_domain
from apollo_plugin.inbox import rpc_adapter as inbox_rpc
from apollo_plugin.inbox import sqlalchemy_store as inbox_storage
from apollo_plugin.live import call_context as live_context
from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.noise import noiseprotocol_adapter
from apollo_plugin.pairing import domain as pairing_domain
from apollo_plugin.pairing import file_store as pairing_file_store
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import (
    jsonrpc_adapter,
    message_codec,
    session_handler,
    upload_buffer,
    wire_models,
)
from apollo_plugin.screen import domain as screen_domain
from apollo_plugin.screen import rpc_adapter as screen_rpc
from apollo_plugin.shared import session_requests
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Awaitable, Callable

_FIXED_TIME = dt.datetime(2026, 12, 11, 18, 0, tzinfo=dt.UTC)
_FIXED_TIME_MS = chat_domain.datetime_to_epoch_ms(_FIXED_TIME)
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
        self.receiving = asyncio.Event()

    async def recv_bytes(self) -> bytes | None:
        self.receiving.set()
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


class _StubDispatcher:
    def __init__(self, *, fail_unavailable: bool = False) -> None:
        self.fail_unavailable = fail_unavailable
        self.messages: list[chat_domain.InboundChatMessage] = []
        self.pending_kind: chat_domain.PendingKind | None = None
        self.stopped: list[tuple[str, chat_domain.AuthenticatedSender]] = []

    async def dispatch_message(
        self,
        message: chat_domain.InboundChatMessage,
    ) -> chat_domain.PendingKind | None:
        if self.fail_unavailable:
            raise chat_domain.GatewayUnavailableError
        self.messages.append(message)
        return self.pending_kind

    async def cancel_queued(
        self,
        conversation_id: str,
        client_message_id: str,
        *,
        sender: chat_domain.AuthenticatedSender,
    ) -> bool:
        for message in self.messages:
            if (
                message.conversation_id == conversation_id
                and message.client_message_id == client_message_id
                and message.sender == sender
            ):
                self.messages.remove(message)
                return True
        return False

    async def stop_conversation(
        self,
        conversation_id: str,
        *,
        sender: chat_domain.AuthenticatedSender,
    ) -> bool:
        if self.fail_unavailable:
            raise chat_domain.GatewayUnavailableError
        self.stopped.append((conversation_id, sender))
        return True


class _InMemoryConversationStore:
    def __init__(self) -> None:
        self.items: dict[str, conversations.ConversationSummary] = {}

    async def list_conversations(self) -> tuple[conversations.ConversationSummary, ...]:
        return tuple(
            sorted(
                self.items.values(),
                key=lambda item: item.updated_at_ms,
                reverse=True,
            ),
        )

    async def get_conversation(
        self,
        conversation_id: str,
        *,
        include_history: bool = True,
    ) -> conversations.ConversationSummary | None:
        summary = self.items.get(conversation_id)
        if summary is None or include_history:
            return summary
        return dataclasses.replace(
            summary, latest_message_id=None, latest_message_preview=None
        )

    async def rename_conversation(
        self,
        conversation_id: str,
        title: str,
    ) -> conversations.ConversationSummary:
        existing = self.items.get(conversation_id)
        if existing is None:
            msg = f"conversation {conversation_id!r} not found"
            raise conversations.ConversationNotFoundError(msg)
        for other_id, other in self.items.items():
            if other_id != conversation_id and other.title == title:
                msg = f"Title '{title}' is already in use by session {other_id}"
                raise conversations.ConversationConflictError(msg)
        updated = conversations.ConversationSummary(
            conversation_id=conversation_id,
            title=title,
            title_source=conversations.TitleSource.USER,
            latest_message_id=existing.latest_message_id,
            created_at_ms=existing.created_at_ms,
            updated_at_ms=existing.updated_at_ms,
        )
        self.items[conversation_id] = updated
        return updated

    async def delete_conversation(self, conversation_id: str) -> bool:
        return self.items.pop(conversation_id, None) is not None


@dataclasses.dataclass
class _RpcHarness:
    devices: credentials_domain.SecretsService
    keypair: credentials_domain.KeyPair
    pairing_psk: bytes
    pairing_challenge_id: str
    inbox: inbox_domain.InboxService
    dispatcher: _StubDispatcher
    conversation_store: _InMemoryConversationStore
    conversation_service: conversations.ConversationService
    history_store: message_store.SqlAlchemyMessageStore
    chat_service: chat_domain.ChatService
    flush_scheduler: event_broadcaster.AsyncioDeltaFlushScheduler
    dedup_store: sqlalchemy_store.SqlAlchemyClientMessageDedupStore
    handler: session_handler.NoiseRpcSessionHandler
    screens: screen_domain.ScreenService


def _device_store(tmp_path: pathlib.Path) -> credentials_domain.SecretsService:
    generator = crypto_adapter.X25519KeyPairGenerator()
    repo = file_store.FileSecretsRepository(tmp_path / "secrets.json", generator)
    return credentials_domain.SecretsService(
        repository=repo,
        key_generator=generator,
        clock=lambda: _FIXED_TIME,
        lock=repo.lock,
    )


def _build_rpc_harness(
    tmp_path: pathlib.Path,
    *,
    choose_emoji: Callable[[str], Awaitable[str | None]] | None = None,
) -> _RpcHarness:
    secrets_service = _device_store(tmp_path)
    keypair = secrets_service.ensure_identity()
    secrets_service.add_device(
        credentials_domain.PairedDevice(
            device_id="phone-a",
            name="Phone A",
            shared_secret=_PHONE_A_PSK,
            preview_key=bytes([0xA1] * 32),
            paired_at=_FIXED_TIME,
            last_seen_at=_FIXED_TIME,
        ),
    )
    secrets_service.add_device(
        credentials_domain.PairedDevice(
            device_id="phone-b",
            name="Phone B",
            shared_secret=_PHONE_B_PSK,
            preview_key=bytes([0xB2] * 32),
            paired_at=_FIXED_TIME,
            last_seen_at=_FIXED_TIME,
        ),
    )
    pairing_service = pairing_domain.PairingService(
        secrets_service=secrets_service,
        token_store=pairing_file_store.FilePairingTokenStore(tmp_path / "pairing.json"),
        clock=lambda: _FIXED_TIME,
        random_bytes=pairing_file_store.SecretsRandomBytesGenerator(),
        relay_resolver=lambda: relay_domain.RelayConfig("wss://relay.example.com"),
    )
    pairing_session = pairing_service.create_pairing_session()
    engine = sqlalchemy_db.create_sqlite_engine(tmp_path / "apollo.db")
    dedup_store = sqlalchemy_store.SqlAlchemyClientMessageDedupStore(engine)
    hub = event_broadcaster.SessionEventHub()
    index = sync_adapter.ConversationIndex("test")
    publisher = event_broadcaster.RpcChatEventPublisher(
        hub, invalidate=index.invalidate
    )
    flush_scheduler = event_broadcaster.AsyncioDeltaFlushScheduler()
    dispatcher = _StubDispatcher()
    conversation_store = _InMemoryConversationStore()

    async def _exists(conversation_id: str) -> bool:
        return conversation_id in conversation_store.items

    inbox_store = inbox_storage.SqlAlchemyInboxStore(engine)
    inbox = inbox_domain.InboxService(
        store=inbox_store,
        publish=inbox_rpc.InboxEventPublisher(hub, inbox_store).publish,
        conversation_exists=_exists,
        now_ms=lambda: _FIXED_TIME_MS,
    )
    chat_ref: list[chat_domain.ChatService] = []
    conversation_service = conversations.ConversationService(
        conversations.ConversationDependencies(
            store=conversation_store,
            event_publisher=publisher,
            reads=sqlalchemy_store.SqlAlchemyConversationReadStore(engine),
            emojis=conversations.ConversationEmojis(
                sqlalchemy_store.SqlAlchemyConversationEmojiStore(engine), choose_emoji
            )
            if choose_emoji
            else None,
            clock=lambda: _FIXED_TIME,
            scheduler=flush_scheduler,
            is_turn_active=lambda conv_id: (
                bool(chat_ref) and chat_ref[0].has_active_turn(conv_id)
            ),
            on_conversation_deleted=lambda conv_id: (
                chat_ref[0].clear_conversation_state(conv_id) if chat_ref else None
            ),
        ),
    )
    history_store = message_store.SqlAlchemyMessageStore(engine)
    files = attachment_store.SqlAlchemyAttachmentStore(
        engine, id_factory=lambda: "1" * 32
    )
    screens = screen_domain.ScreenService(
        requester=screen_rpc.HubScreenRequester(hub),
        queue=session_requests.RequestQueue(),
        attachments=files,
        next_id=lambda: "look",
    )
    hub.set_screen_observer(screens)
    chat_service = chat_domain.ChatService(
        dataclasses.replace(
            stubs.CHAT,
            dedup_store=dedup_store,
            attachment_store=files,
            dispatcher=dispatcher,
            event_publisher=publisher,
            messages=history_store,
            clock=lambda: _FIXED_TIME,
            flush_scheduler=flush_scheduler,
            turn_lifecycle_listener=conversation_service,
            inbox=inbox,
        ),
        delta_batch_config=chat_domain.DeltaBatchConfig(
            interval=dt.timedelta(milliseconds=10),
            max_bytes=4096,
            reply_hold_chars=0,
        ),
    )
    chat_ref.append(chat_service)
    conv_adapter = rpc_adapter.ConversationRpcAdapter(
        conversation_service=conversation_service,
        inbox=inbox,
    )
    history_service = history.HistoryService(store=history_store)
    history_adapter = rpc_adapter.HistoryRpcAdapter(
        history_service=history_service,
    )
    search_adapter = rpc_adapter.SearchRpcAdapter(
        search_service=search.SearchService(
            index=search_index.SqliteMessageIndex(engine)
        ),
    )
    hub.set_catchup_events_factory(
        stream_snapshot=chat_service.stream_snapshot,
        factory=lambda: publisher.build_catchup_events(
            chat_service.snapshot_active_turns(),
            pending_messages=chat_service.pending_messages(),
            timestamp_ms=chat_domain.datetime_to_epoch_ms(_FIXED_TIME),
        ),
    )

    uploads = upload_buffer.UploadStore(flush_scheduler)

    def _build_server(
        context: rpc_domain.RpcSessionContext,
    ) -> rpc_domain.RpcSessionServer:
        chat_handler: rpc_adapter.ChatRpcAdapter | None = None
        conv_handler: rpc_adapter.ConversationRpcAdapter | None = None
        hist_handler: rpc_adapter.HistoryRpcAdapter | None = None
        observer: rpc_domain.SessionEventObserver | None = None
        if context.authenticated_device is not None:
            chat_handler = rpc_adapter.ChatRpcAdapter(
                chat_service=chat_service,
                sender=chat_domain.AuthenticatedSender(
                    device_id=context.authenticated_device.device_id,
                    device_name=context.authenticated_device.device_name,
                ),
            )
            conv_handler = conv_adapter
            hist_handler = history_adapter
            observer = hub
        rpc_service = rpc_domain.CoreRpcService(
            plugin_version="0.1.0",
            handlers=rpc_domain.RpcHandlers(
                pair_handler=context.pair_handler,
                send_handler=chat_handler,
                get_attachment_handler=chat_handler,
                stop_handler=chat_handler,
                cancel_queued_handler=chat_handler,
                add_spoken_lines_handler=chat_handler,
                sync_handler=sync_adapter.SyncSession(
                    index=index,
                    service=conversation_service,
                    inbox=inbox,
                    prompts=lambda: (),
                )
                if conv_handler
                else None,
                read_conversation_handler=conv_handler,
                rename_handler=conv_handler,
                delete_handler=conv_handler,
                history_handler=hist_handler,
                search_handler=search_adapter if hist_handler else None,
                read_inbox_handler=inbox_rpc.InboxRpcAdapter(inbox)
                if observer
                else None,
                share_screen_handler=screen_rpc.ScreenRpcAdapter(screens)
                if observer
                else None,
            ),
        )
        return jsonrpc_adapter.JsonRpcNoiseServer(
            rpc_service,
            event_observer=observer,
            uploads=uploads.connect(context.authenticated_device.device_id)
            if context.authenticated_device
            else None,
        )

    handler = session_handler.NoiseRpcSessionHandler(
        secrets_provider=secrets_service,
        cipher_factory=noiseprotocol_adapter.NoiseProtocolCipherFactory(),
        rpc_server_factory=_build_server,
        on_device_revoked=uploads.discard,
        pairing_challenge_provider=pairing_service,
    )
    return _RpcHarness(
        inbox=inbox,
        devices=secrets_service,
        keypair=keypair,
        pairing_psk=pairing_session.payload.pairing_secret,
        pairing_challenge_id=pairing_session.token.challenge_id,
        dispatcher=dispatcher,
        conversation_store=conversation_store,
        conversation_service=conversation_service,
        history_store=history_store,
        chat_service=chat_service,
        flush_scheduler=flush_scheduler,
        dedup_store=dedup_store,
        handler=handler,
        screens=screens,
    )


async def _recv_json(
    channel: noise_domain.NoiseEncryptedChannel,
) -> dict[str, Any]:
    raw = await channel.recv_message()
    assert raw is not None
    return message_codec.decode(raw)


async def _request(
    channel: noise_domain.NoiseEncryptedChannel,
    method: str,
    data: dict[str, Any],
) -> dict[str, Any]:
    await channel.send_message(
        message_codec.encode(jsonrpcclient.request(method, params=data, id=1))
    )
    return await _recv_json(channel)


def _upload_chunk(offset: int, data: bytes) -> dict[str, Any]:
    return {
        "client_message_id": "upload",
        "offset": offset,
        "data": data,
    }


async def _upload_offset(
    channel: noise_domain.NoiseEncryptedChannel, message_id: str
) -> int:
    reply = await _request(channel, "upload_offset", {"client_message_id": message_id})
    offset = reply["result"]["next_offset"]
    assert isinstance(offset, int)
    return offset


def _staged_send(data: bytes) -> dict[str, Any]:
    return {
        "conversation_id": "thread",
        "client_message_id": "upload",
        "text": "",
        "attachments": [
            {
                "name": "photo.jpg",
                "mime_type": "image/jpeg",
                "size_bytes": len(data),
                "sha256": hashlib.sha256(data).hexdigest(),
                "inline_image": False,
            }
        ],
    }


async def _select_conversation(
    channel: noise_domain.NoiseEncryptedChannel, conversation_id: str
) -> dict[str, Any]:
    return await _request(
        channel, "visibility", {"conversation_id": conversation_id, "previews": []}
    )


async def _connect_client(
    harness: _RpcHarness,
    *,
    psk: bytes,
    device_id: str | None,
    session_id: str,
    handshake_message: bytes | None = None,
) -> tuple[noise_domain.NoiseEncryptedChannel, asyncio.Task[None]]:
    init_transport, resp_transport = _make_channel_pair()
    session = harness.handler.admit(
        relay_domain.AppConnectSignal(
            session_id=session_id,
            mailbox_id=harness.keypair.mailbox_id,
            device_id=device_id,
            challenge_id=harness.pairing_challenge_id if device_id is None else None,
        )
    )
    assert session is not None
    server_task = asyncio.create_task(session(resp_transport))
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
        initial_payload=handshake_message or b"",
    )
    if handshake_message is None:
        hello_req = jsonrpcclient.request_json(
            rpc_domain.METHOD_HELLO,
            params={"protocol_version": rpc_domain.PROTOCOL_VERSION},
            id="hello",
        )
        await client_channel.send_message(hello_req.encode("utf-8"))
        hello_reply = await _recv_json(client_channel)
        assert hello_reply["result"]["protocol_version"] == rpc_domain.PROTOCOL_VERSION
    return client_channel, server_task


async def _close_sessions(
    harness: _RpcHarness,
    sessions: list[
        tuple[noise_domain.NoiseEncryptedChannel | None, asyncio.Task[None] | None]
    ],
) -> None:
    tasks: list[asyncio.Task[None]] = []
    for channel, task in sessions:
        if channel is not None:
            await channel.close()
        if task is not None:
            tasks.append(task)
    if tasks:
        await asyncio.gather(*tasks)
    harness.chat_service.close()
    harness.flush_scheduler.close()
    harness.dedup_store.close()


class TestIncrementalSync:
    def test_should_keep_a_stable_summary_snapshot_while_other_devices_sync(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            store = harness.conversation_store.items
            for key in range(150):
                store[str(key)] = conversations.ConversationSummary(
                    str(key), None, None, key + 1, 100, 100
                )
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="a"
            )
            tablet = await _connect_client(
                harness, psk=_PHONE_B_PSK, device_id="phone-b", session_id="b"
            )
            try:
                params = {"inbox_revision": 0}
                first = (await _request(phone[0], "sync", params))["result"]
                del store["149"]
                await _request(tablet[0], "sync", params)
                second = (
                    await _request(
                        phone[0],
                        "sync",
                        {**params, "continuation": first["continuation"]},
                    )
                )["result"]
                assert "continuation" not in second
                assert [
                    item["conversation_id"]
                    for item in first["conversations"] + second["conversations"]
                ] == [str(key) for key in range(150)]
                delta = (
                    await _request(
                        phone[0],
                        "sync",
                        {
                            **params,
                            "conversation_cursor": second["conversation_cursor"],
                        },
                    )
                )["result"]
                assert delta["deleted_conversation_ids"] == ["149"]
                assert delta["conversations"] == []
            finally:
                await _close_sessions(harness, [phone, tablet])

        asyncio.run(scenario())

    def test_should_return_edits_and_deletions_since_each_devices_cursor(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            store = harness.conversation_store.items
            for key in ("keep", "rename", "gone"):
                store[key] = conversations.ConversationSummary(
                    key, key, None, 1, 100, 100
                )
            harness.inbox.deliver(title=None, content="Report")
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="a"
            )
            tablet = await _connect_client(
                harness, psk=_PHONE_B_PSK, device_id="phone-b", session_id="b"
            )
            try:
                first = (await _request(phone[0], "sync", {"inbox_revision": 0}))[
                    "result"
                ]
                params = {
                    "inbox_revision": first["inbox_revision"],
                    "conversation_cursor": first["conversation_cursor"],
                }
                store["rename"] = dataclasses.replace(store["rename"], title="Café")
                del store["gone"]
                await harness.inbox.mark_read(1)
                await _recv_json(phone[0])
                await _recv_json(tablet[0])
                delta = (await _request(phone[0], "sync", params))["result"]
                assert delta["reset_conversations"] is False
                assert [item["title"] for item in delta["conversations"]] == ["Café"]
                assert delta["deleted_conversation_ids"] == ["gone"]
                assert delta["inbox"] == [{**first["inbox"][0], "is_read": True}]
                assert (await _request(tablet[0], "sync", params))["result"] == delta
                latest = {
                    "conversation_cursor": delta["conversation_cursor"],
                    "inbox_revision": delta["inbox_revision"],
                }
                same = (await _request(phone[0], "sync", latest))["result"]
                assert same == {
                    **delta,
                    "conversations": [],
                    "inbox": [],
                    "deleted_conversation_ids": [],
                }
                reset = (
                    await _request(
                        phone[0], "sync", {**latest, "conversation_cursor": "expired:0"}
                    )
                )["result"]
                assert reset["reset_conversations"] is True
                assert [item["conversation_id"] for item in reset["conversations"]] == [
                    "keep",
                    "rename",
                ]
                assert reset["inbox"] == []
            finally:
                await _close_sessions(harness, [phone, tablet])

        asyncio.run(scenario())

    def test_should_page_escaped_reports_and_resume_after_a_completed_card(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            report = "𐍈" * 750_000
            harness.inbox.deliver(title="One", content=report)
            harness.inbox.deliver(title="Two", content=report)
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="a"
            )
            try:
                first = (await _request(phone[0], "sync", {"inbox_revision": 0}))[
                    "result"
                ]
                assert [card["title"] for card in first["inbox"]] == ["One"]
                resume = {
                    "inbox_revision": first["inbox_revision"],
                    "conversation_cursor": first["conversation_cursor"],
                }
                last = (
                    await _request(
                        phone[0],
                        "sync",
                        {**resume, "continuation": first["continuation"]},
                    )
                )["result"]
                assert [card["title"] for card in last["inbox"]] == ["Two"]
                assert last["inbox"][0]["content"] == report
                assert "continuation" not in last
                resumed = (await _request(phone[0], "sync", resume))["result"]
                assert resumed == {**last, "reset_conversations": False}
                stale = await _request(
                    phone[0], "sync", {**resume, "continuation": first["continuation"]}
                )
                assert stale["error"]["code"] == -32602
            finally:
                await _close_sessions(harness, [phone])

        asyncio.run(scenario())

    def test_should_keep_a_single_oversized_card_atomic(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            report = "𐍈" * 1_400_000
            harness.inbox.deliver(title=None, content=report)
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="a"
            )
            try:
                params = {"inbox_revision": 0}
                parts = []
                page = (await _request(phone[0], "sync", params))["result"]
                while "continuation" in page:
                    assert page["inbox_revision"] == 0
                    parts.append(page["inbox_prefix"])
                    params["continuation"] = page["continuation"]
                    page = (await _request(phone[0], "sync", params))["result"]
                assert page["inbox_revision"] == 1
                assert "".join(parts) + page["inbox"][0]["content"] == report
            finally:
                await _close_sessions(harness, [phone])

        asyncio.run(scenario())

    def test_should_keep_history_in_order_when_a_page_exceeds_the_byte_limit(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            text = "𐍈" * 750_000
            messages = tuple(
                history.HistoryMessage(key, chat_domain.MessageRole.USER, text, 100)
                for key in (2, 3)
            )
            harness.history_store.save(
                chat_domain.ChatMessageEvent(
                    "other", chat_domain.MessageRole.USER, "first", 99
                )
            )
            for item in messages:
                harness.history_store.save(
                    chat_domain.ChatMessageEvent(
                        "trip", item.role, item.content, item.timestamp_ms
                    )
                )
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="a"
            )
            try:
                for extra, expected in (
                    ({"after_id": 1}, messages[0]),
                    ({}, messages[1]),
                ):
                    result = (
                        await _request(
                            phone[0], "history", {"conversation_id": "trip", **extra}
                        )
                    )["result"]
                    assert result["has_more"] is True
                    assert result["fingerprint"] == history.compute_page_fingerprint(
                        (expected,)
                    )
                    assert [item["message_id"] for item in result["messages"]] == [
                        expected.message_id
                    ]
            finally:
                await _close_sessions(harness, [phone])

        asyncio.run(scenario())


class TestSyncAlongWithTheHandshake:
    @staticmethod
    async def _connect(
        harness: _RpcHarness,
        *,
        psk: bytes = _PHONE_A_PSK,
        device_id: str | None = "phone-a",
        version: int = rpc_domain.PROTOCOL_VERSION,
        **position: object,
    ) -> tuple[noise_domain.NoiseEncryptedChannel, asyncio.Task[None]]:
        hello = jsonrpcclient.request(
            "hello",
            params={"protocol_version": version, "sync_from": position},
            id="hello",
        )
        return await _connect_client(
            harness,
            psk=psk,
            device_id=device_id,
            session_id="with-sync",
            handshake_message=message_codec.encode(hello),
        )

    def test_should_answer_exactly_like_a_sync_request(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            store = harness.conversation_store.items
            store["trip"] = conversations.ConversationSummary(
                "trip", "Café 🚆", None, 1, 100, 100
            )
            store["gone"] = conversations.ConversationSummary(
                "gone", "Old", None, 2, 100, 100
            )
            harness.inbox.deliver(title=None, content="Report")
            asked = await _connect_client(
                harness, psk=_PHONE_B_PSK, device_id="phone-b", session_id="asked"
            )
            fresh = await self._connect(harness, inbox_revision=0)
            try:
                first = await _recv_json(fresh[0])
                assert first["method"] == "synced"
                result = first["params"]["result"]
                everything = await _request(asked[0], "sync", {"inbox_revision": 0})
                assert result == everything["result"]

                position = {
                    "inbox_revision": result["inbox_revision"],
                    "conversation_cursor": result["conversation_cursor"],
                }
                del store["gone"]
                await fresh[0].close()
                await fresh[1]
                again = await self._connect(harness, **position)
                changes = (await _recv_json(again[0]))["params"]["result"]
                assert changes["deleted_conversation_ids"] == ["gone"]
                assert changes["conversations"] == []
                assert changes["inbox"] == []
            finally:
                await _close_sessions(harness, [asked, fresh, again])

        asyncio.run(asyncio.wait_for(scenario(), timeout=5))

    def test_should_continue_a_long_sync_with_ordinary_requests(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            for key in range(150):
                harness.conversation_store.items[str(key)] = (
                    conversations.ConversationSummary(
                        str(key), None, None, key + 1, 100, 100
                    )
                )
            phone = await self._connect(harness, inbox_revision=0)
            try:
                first = (await _recv_json(phone[0]))["params"]["result"]
                rest = await _request(
                    phone[0],
                    "sync",
                    {"inbox_revision": 0, "continuation": first["continuation"]},
                )
                assert [
                    item["conversation_id"]
                    for item in first["conversations"] + rest["result"]["conversations"]
                ] == [str(key) for key in range(150)]
            finally:
                await _close_sessions(harness, [phone])

        asyncio.run(asyncio.wait_for(scenario(), timeout=5))

    def test_should_reset_when_the_cursor_is_from_before_a_restart(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            phone = await self._connect(
                harness, inbox_revision=0, conversation_cursor="expired:9"
            )
            try:
                synced = await _recv_json(phone[0])
                assert synced["params"]["result"]["reset_conversations"] is True
            finally:
                await _close_sessions(harness, [phone])

        asyncio.run(asyncio.wait_for(scenario(), timeout=5))

    def test_should_tell_an_unpaired_phone_nothing(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            harness.inbox.deliver(title=None, content="Private")
            unpaired = await self._connect(
                harness, psk=harness.pairing_psk, device_id=None, inbox_revision=0
            )
            try:
                reply = await _request(unpaired[0], "sync", {"inbox_revision": 0})
                assert reply["error"]["data"]["reason"] == "unauthorized"
            finally:
                await _close_sessions(harness, [unpaired])

        asyncio.run(asyncio.wait_for(scenario(), timeout=5))

    @pytest.mark.parametrize(
        "changes",
        [
            {"version": rpc_domain.PROTOCOL_VERSION - 1, "inbox_revision": 0},
            {"inbox_revision": -1},
            {"inbox_revision": 0, "conversation_cursor": "x" * 129},
        ],
        ids=["old version", "invalid revision", "overlong cursor"],
    )
    def test_should_not_sync_after_a_refused_hello(
        self, tmp_path: pathlib.Path, changes: dict[str, Any]
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            phone = await self._connect(harness, **changes)
            try:
                reply = await _request(phone[0], "history", {"conversation_id": "a/b"})
                assert "error" in reply
            finally:
                await _close_sessions(harness, [phone])

        asyncio.run(asyncio.wait_for(scenario(), timeout=5))

    def test_should_tell_someone_replaying_the_first_message_nothing(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            harness.inbox.deliver(title=None, content="Private")
            cipher = noiseprotocol_adapter.NoiseProtocolCipherFactory().create(
                noise_domain.NoiseHandshakeConfig(
                    role=noise_domain.NoiseRole.INITIATOR,
                    psk=_PHONE_A_PSK,
                    remote_static_public_key=harness.keypair.public_key,
                ),
            )
            first_message = cipher.write_handshake_message(
                message_codec.encode(
                    jsonrpcclient.request(
                        "hello",
                        params={
                            "protocol_version": rpc_domain.PROTOCOL_VERSION,
                            "sync_from": {"inbox_revision": 0},
                        },
                    )
                )
            )
            seen: list[list[bytes]] = []
            for session_id in ("original", "replayed"):
                phone, plugin = _make_channel_pair()
                session = harness.handler.admit(
                    relay_domain.AppConnectSignal(
                        session_id, harness.keypair.mailbox_id, "phone-a"
                    )
                )
                assert session is not None
                task = asyncio.create_task(session(plugin))
                await phone.send_bytes(first_message)
                frames = [await phone.recv_bytes(), await phone.recv_bytes()]
                seen.append([frame for frame in frames if frame is not None])
                await phone.close()
                await task

            original, replayed = seen
            cipher.read_handshake_message(original[0])
            assert b"Private" not in b"".join(replayed)
            assert set(original).isdisjoint(replayed)
            with pytest.raises(noise_domain.NoiseAuthenticationError):
                cipher.decrypt(replayed[1])
            await _close_sessions(harness, [])

        asyncio.run(asyncio.wait_for(scenario(), timeout=5))


class TestScreenOverNoise:
    def test_should_keep_a_picture_out_of_chat_and_delete_it_with_the_conversation(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            harness.conversation_store.items["trip"] = (
                conversations.ConversationSummary("trip", "Trip", None, 1, 100, 200)
            )
            harness.history_store.save(
                chat_domain.ChatMessageEvent(
                    "trip", chat_domain.MessageRole.USER, "What is this?", 100
                )
            )
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="a"
            )
            history_params = {"conversation_id": "trip"}
            sync_params = {"inbox_revision": 0}
            download = {"id": "1" * 32}
            jpeg = b"\xff\xd8\xff" + b"\x00" * (screen_domain.MAX_JPEG_BYTES - 3)
            try:
                history_before = await _request(phone[0], "history", history_params)
                sync_before = await _request(phone[0], "sync", sync_params)
                await _request(
                    phone[0],
                    "visibility",
                    {
                        "conversation_id": None,
                        "previews": [],
                        "screen_conversation_id": "trip",
                    },
                )
                look = asyncio.create_task(harness.screens.look("trip"))
                assert await _recv_json(phone[0]) == {
                    "jsonrpc": "2.0",
                    "method": "screen_request",
                    "params": {"request_id": "look", "conversation_id": "trip"},
                }
                reply = await _request(
                    phone[0],
                    "share_screen",
                    {
                        "request_id": "look",
                        "app": "Café 🚆",
                        "data": jpeg,
                    },
                )
                assert reply["result"] == {"accepted": True}
                assert await look == screen_domain.Picture("Café 🚆", "1" * 32, jpeg)

                saved = await _request(phone[0], "get_attachment", download)
                assert saved["result"]["data"] == jpeg[: attachments.CHUNK_BYTES]
                assert (
                    await _request(phone[0], "history", history_params)
                    == history_before
                )
                assert await _request(phone[0], "sync", sync_params) == sync_before

                deleted = await _request(phone[0], "delete", history_params)
                assert deleted["params"]["action"] == "deleted"
                assert (await _recv_json(phone[0]))["result"]["deleted"] is True
                missing = await _request(phone[0], "get_attachment", download)
                assert missing["error"]["data"]["reason"] == "not_found"
            finally:
                await _close_sessions(harness, [phone])

        asyncio.run(asyncio.wait_for(scenario(), timeout=5))

    @pytest.mark.parametrize(
        ("offer", "passed_on"),
        [
            (
                {"can_show_screen": True, "can_control_phone": True},
                (True, True, False, ()),
            ),
            ({"can_show_screen": True}, (True, False, False, ())),
            (
                {
                    "from_live": True,
                    "call_context": [{"speaker": "voice", "text": "Tomorrow?"}],
                },
                (
                    False,
                    False,
                    True,
                    (live_context.SpokenTurn(live_context.Speaker.VOICE, "Tomorrow?"),),
                ),
            ),
            ({}, (False, False, False, ())),
        ],
        ids=["screen and control", "screen only", "from Live", "nothing"],
    )
    def test_should_pass_on_what_the_phone_says_with_a_message(
        self,
        tmp_path: pathlib.Path,
        offer: dict[str, object],
        passed_on: tuple[bool, bool, bool, tuple[live_context.SpokenTurn, ...]],
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="a"
            )
            try:
                await _request(
                    phone[0],
                    "send",
                    {
                        "conversation_id": "trip",
                        "client_message_id": "message-1",
                        "text": "Öffne die Karte 🗺",
                        **offer,
                    },
                )
                [message] = harness.dispatcher.messages
                assert (
                    message.can_show_screen,
                    message.can_control_phone,
                    message.from_live,
                    message.call_context,
                ) == passed_on
            finally:
                await _close_sessions(harness, [phone])

        asyncio.run(asyncio.wait_for(scenario(), timeout=5))

    def test_should_show_a_live_call_on_every_device(
        self, tmp_path: pathlib.Path
    ) -> None:
        asked: list[dict[str, object]] = [
            {"speaker": "user", "text": "Olá! 🚆"},
            {"speaker": "voice", "text": "Hey. " * 1000},
            {"speaker": "user", "text": "Find a train", "is_request": True},
        ]
        thanks: dict[str, object] = {"speaker": "user", "text": "Thanks"}

        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="a"
            )
            other = await _connect_client(
                harness, psk=_PHONE_B_PSK, device_id="phone-b", session_id="b"
            )
            try:
                send = {
                    "conversation_id": "trip",
                    "client_message_id": "message-1",
                    "text": "Find a train",
                    "spoken_lines": asked,
                }
                await _request(phone[0], "send", send)
                await harness.chat_service.on_turn_started(
                    "trip", client_message_id="message-1"
                )
                await phone[0].send_message(
                    message_codec.encode(
                        jsonrpcclient.request(
                            "add_spoken_lines",
                            params={"conversation_id": "trip", "lines": [thanks]},
                            id=2,
                        )
                    )
                )
                seen = [await _recv_json(other[0])]
                while seen[-1]["method"] != "spoken_lines":
                    seen.append(await _recv_json(other[0]))

                [shown] = [item for item in seen if item["method"] == "message"]
                assert shown["params"]["content"] == "Find a train"
                assert shown["params"]["spoken_lines"] == asked
                assert seen[-1]["params"] == {
                    "conversation_id": "trip",
                    "message_id": shown["params"]["message_id"],
                    "lines": [*asked, thanks],
                }
            finally:
                await _close_sessions(harness, [phone, other])

        asyncio.run(asyncio.wait_for(scenario(), timeout=5))

    def test_should_refuse_a_picture_from_an_unpaired_phone(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            unpaired = await _connect_client(
                harness, psk=harness.pairing_psk, device_id=None, session_id="pairing"
            )
            try:
                reply = await _request(
                    unpaired[0],
                    "share_screen",
                    {"request_id": "look", "error": "closed"},
                )
                assert reply["error"]["data"]["reason"] == "unauthorized"
            finally:
                await _close_sessions(harness, [unpaired])

        asyncio.run(asyncio.wait_for(scenario(), timeout=5))


class TestInboxReplies:
    def test_should_only_allow_one_pending_reply_and_release_deleted_threads(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            inbox = harness.inbox
            card = inbox.deliver(title=None, content="First")
            other = inbox.deliver(title=None, content="Second")
            try:
                async with inbox.reply_to(card.card_id, "thread"):
                    with pytest.raises(
                        inbox_domain.ReplyConflictError, match="already has"
                    ):
                        async with inbox.reply_to(card.card_id, "second"):
                            pytest.fail("Duplicate reply was dispatched")
                    with pytest.raises(
                        inbox_domain.ReplyConflictError, match="already belongs"
                    ):
                        async with inbox.reply_to(other.card_id, "thread"):
                            pytest.fail("Two cards claimed the same thread")
                assert inbox.for_conversation("thread") == dataclasses.replace(
                    card, is_read=True, conversation_id="thread"
                )
                await inbox.unlink_conversation("thread")
                assert inbox.for_conversation("thread") is None
                assert [
                    item for _, item in inbox.changes(after_revision=0, limit=2)
                ] == [other, dataclasses.replace(card, is_read=True)]
            finally:
                await _close_sessions(harness, [])

        asyncio.run(_scenario())


class TestConversationEmojiOverNoise:
    def test_should_share_one_emoji_live_and_on_sync_after_rename(
        self, tmp_path: pathlib.Path
    ) -> None:
        excerpts: list[str] = []

        async def choose(text: str) -> str:
            excerpts.append(text)
            return "👩🏽‍💻"

        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path, choose_emoji=choose)
            harness.conversation_store.items["code"] = (
                conversations.ConversationSummary("code", "Code", None, 15, 100, 200)
            )
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="a"
            )
            tablet = await _connect_client(
                harness, psk=_PHONE_B_PSK, device_id="phone-b", session_id="b"
            )
            service = harness.conversation_service
            try:
                service.suggest_emoji("code", "Hello!")
                service.suggest_emoji("code", "/help")
                service.suggest_emoji("code", "開" * 600)
                service.suggest_emoji("code", "different topic")
                async with asyncio.timeout(3):
                    event = await _recv_json(phone[0])
                    assert await _recv_json(tablet[0]) == event
                assert event["method"] == "conversation"
                assert event["params"]["conversation_id"] == "code"
                assert event["params"]["emoji"] == "👩🏽‍💻"
                assert excerpts == ["開" * 500]
                await service.rename_conversation(
                    conversations.RenameConversationRequest("code", "Editor")
                )
                await _recv_json(tablet[0])
                sync = await _request(tablet[0], "sync", {"inbox_revision": 0})
                summary = sync["result"]["conversations"][0]
                assert summary["title"] == "Editor"
                assert summary["emoji"] == "👩🏽‍💻"
            finally:
                await _close_sessions(harness, [phone, tablet])

        asyncio.run(scenario())


class TestConversationReadsOverNoise:
    def test_should_share_advances_and_ignore_stale_reads_across_devices(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            harness.conversation_store.items["trip"] = (
                conversations.ConversationSummary("trip", "Trip", None, 15, 100, 200)
            )
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="a"
            )
            tablet = await _connect_client(
                harness, psk=_PHONE_B_PSK, device_id="phone-b", session_id="b"
            )
            try:
                for source, other, through_id in (
                    (phone, tablet, 9),
                    (tablet, phone, 15),
                ):
                    params = {"conversation_id": "trip", "through_id": through_id}
                    event = await _request(source[0], "read_conversation", params)
                    assert event == {
                        "jsonrpc": "2.0",
                        "method": "conversation_read",
                        "params": params,
                    }
                    assert await _recv_json(other[0]) == event
                    assert (await _recv_json(source[0]))["result"] == params

                for through_id in (9, 15):
                    result = await _request(
                        phone[0],
                        "read_conversation",
                        {"conversation_id": "trip", "through_id": through_id},
                    )
                    assert result["result"] == {
                        "conversation_id": "trip",
                        "through_id": 15,
                    }
                sync = await _request(tablet[0], "sync", {"inbox_revision": 0})
                assert sync["result"]["conversations"] == [
                    {
                        "conversation_id": "trip",
                        "title": "Trip",
                        "title_source": None,
                        "latest_message_id": 15,
                        "latest_message_preview": None,
                        "last_read_message_id": 15,
                        "created_at_ms": 100,
                        "updated_at_ms": 200,
                    }
                ]
            finally:
                harness.conversation_service.close()
                await _close_sessions(harness, [phone, tablet])

        asyncio.run(scenario())

    def test_should_reject_unknown_chats_and_invalid_or_future_read_positions(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            harness.conversation_store.items.update(
                {
                    "trip": conversations.ConversationSummary(
                        "trip", None, None, 7, 100, 200
                    ),
                    "empty": conversations.ConversationSummary(
                        "empty", None, None, None, 100, 200
                    ),
                }
            )
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="a"
            )
            try:
                invalid = jsonrpc_adapter.JSONRPC_INVALID_PARAMS_CODE
                for name, position, code in (
                    ("missing", 1, jsonrpc_adapter.ERROR_CODE_NOT_FOUND),
                    ("bad/id", 1, invalid),
                    ("empty", 1, invalid),
                    ("trip", 0, invalid),
                    ("trip", True, invalid),
                    ("trip", "5", invalid),
                    ("trip", 8, invalid),
                    ("trip", 2**63, invalid),
                ):
                    reply = await _request(
                        phone[0],
                        "read_conversation",
                        {"conversation_id": name, "through_id": position},
                    )
                    assert reply["error"]["code"] == code
                sync = await _request(phone[0], "sync", {"inbox_revision": 0})
                assert all(
                    "last_read_message_id" not in item
                    for item in sync["result"]["conversations"]
                )
            finally:
                harness.conversation_service.close()
                await _close_sessions(harness, [phone])

        asyncio.run(scenario())


class TestChatRpcOverNoise:
    def test_should_restore_only_missed_activity_and_replace_text_on_promotion(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def run() -> None:
            harness = _build_rpc_harness(tmp_path)
            tablet = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="tablet"
            )
            client = await _connect_client(
                harness,
                psk=_PHONE_B_PSK,
                device_id="phone-b",
                session_id="filtered",
                handshake_message=b"",
            )
            phone = client[0]
            service = harness.chat_service
            try:
                assert (await _select_conversation(tablet[0], "trip"))["result"] == {}
                await service.on_turn_started("trip", client_message_id="one")
                started = await _recv_json(tablet[0])
                service.on_tool_start(
                    "trip",
                    activity.ToolStartInput(
                        "search", tool_call_id="call", arguments="Paris"
                    ),
                )
                assert (await _recv_json(tablet[0]))["params"]["status"] == "running"
                await _request(
                    phone, "hello", {"protocol_version": rpc_domain.PROTOCOL_VERSION}
                )
                assert await _recv_json(phone) == started
                service.on_tool_finish(
                    "trip",
                    activity.ToolFinishInput(
                        "search", tool_call_id="call", result="café"
                    ),
                )
                finished = await _recv_json(tablet[0])
                service.on_stream_delta("trip", "朝 " * 100)
                first = await _recv_json(tablet[0])
                preview = await _request(
                    phone, "visibility", {"conversation_id": None, "previews": ["trip"]}
                )
                assert preview["params"] == {
                    **first["params"],
                    "delta": "朝 " * 79 + "朝…",
                    "reset": True,
                }
                assert (await _recv_json(phone))["result"] == {}
                select = {"conversation_id": "trip", "previews": []}
                history = await _request(phone, "visibility", select)
                assert history == {
                    "jsonrpc": "2.0",
                    "method": "activity",
                    "params": {"steps": [finished["params"]]},
                }
                assert (await _recv_json(phone))["params"] == {
                    **first["params"],
                    "reset": True,
                }
                assert (await _recv_json(phone))["result"] == {}
                assert (await _request(phone, "visibility", select))["result"] == {}
                service.on_stream_delta("trip", "End")
                assert await _recv_json(phone) == await _recv_json(tablet[0])
                assert (
                    await _request(
                        phone,
                        "visibility",
                        {"conversation_id": "other", "previews": []},
                    )
                )["result"] == {}
                service.on_interim_message("trip", "Finding trains")
                assert (await _recv_json(tablet[0]))["params"]["reset"] is True
                thought = await _recv_json(tablet[0])
                await service.on_assistant_reply(
                    "trip", "Done", reply_to_client_message_id="one"
                )
                reply = await _recv_json(phone)
                assert reply == await _recv_json(tablet[0])
                assert [
                    step["step_id"] for step in reply["params"]["activity"]["steps"]
                ] == ["call", thought["params"]["step_id"]]
                await service.on_turn_completed("trip", chat_domain.TurnStatus.FINISHED)
                assert await _recv_json(phone) == await _recv_json(tablet[0])
            finally:
                await _close_sessions(harness, [client, tablet])

        asyncio.run(asyncio.wait_for(run(), timeout=5))

    def test_should_replay_queued_drafts_and_remove_only_cancelled_messages(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def run() -> None:
            harness = _build_rpc_harness(tmp_path)
            harness.dispatcher.pending_kind = chat_domain.PendingKind.QUEUED
            first = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="first"
            )
            phone = first[0]
            sessions: list[
                tuple[
                    noise_domain.NoiseEncryptedChannel | None, asyncio.Task[None] | None
                ]
            ] = [first]
            try:
                ids = {"conversation_id": "travel", "client_message_id": "trains"}
                await phone.send_message(
                    jsonrpcclient.request_json(
                        "send", params={**ids, "text": "Direct only"}
                    ).encode()
                )
                event = await _recv_json(phone)
                assert event["method"] == "pending_message"
                assert event["params"] == {
                    **ids,
                    "text": "Direct only",
                    "removed": False,
                    "is_queued": True,
                    "attachments": [],
                }
                assert (await _recv_json(phone))["result"]["pending"] is True
                peer = await _connect_client(
                    harness, psk=_PHONE_B_PSK, device_id="phone-b", session_id="peer"
                )
                sessions.append(peer)
                assert await _recv_json(peer[0]) == event
                cancel = jsonrpcclient.request_json(
                    "cancel_queued", params=ids
                ).encode()
                await phone.send_message(cancel)
                removed = await _recv_json(phone)
                assert removed["params"]["removed"] is True
                assert await _recv_json(peer[0]) == removed
                assert (await _recv_json(phone))["result"] == {"cancelled": True}
                await phone.send_message(cancel)
                assert (await _recv_json(phone))["result"] == {"cancelled": False}
            finally:
                await _close_sessions(harness, sessions)

        asyncio.run(asyncio.wait_for(run(), timeout=5))

    def test_should_disconnect_all_idle_sessions_only_for_the_revoked_device(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def run() -> None:
            harness = _build_rpc_harness(tmp_path)
            first = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="first"
            )
            second = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="second"
            )
            peer = await _connect_client(
                harness, psk=_PHONE_B_PSK, device_id="phone-b", session_id="peer"
            )
            try:
                _device_store(tmp_path).revoke_device("phone-a")

                async with asyncio.timeout(2):
                    assert await first[0].recv_message() is None
                    assert await second[0].recv_message() is None
                    await peer[0].send_message(
                        jsonrpcclient.request_json(
                            "hello",
                            params={"protocol_version": rpc_domain.PROTOCOL_VERSION},
                        ).encode()
                    )
                    reply = await _recv_json(peer[0])
                    assert (
                        reply["result"]["protocol_version"]
                        == rpc_domain.PROTOCOL_VERSION
                    )
            finally:
                await _close_sessions(harness, [first, second, peer])

        asyncio.run(run())

    def test_should_block_messages_and_events_as_soon_as_pairing_is_removed(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def run() -> None:
            harness = _build_rpc_harness(tmp_path)
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="first"
            )
            peer = await _connect_client(
                harness, psk=_PHONE_B_PSK, device_id="phone-b", session_id="peer"
            )
            request = jsonrpcclient.request_json(
                "send",
                params={
                    "conversation_id": "thread",
                    "client_message_id": "revoked",
                    "text": "Do not dispatch",
                },
            )
            try:
                _device_store(tmp_path).revoke_device("phone-a")
                harness.inbox.deliver(title=None, content="Private")
                async with asyncio.timeout(2):
                    await harness.inbox.publish_arrivals()
                    await phone[0].send_message(request.encode())
                    assert await phone[0].recv_message() is None
                    assert harness.dispatcher.messages == []
                    assert (await _recv_json(peer[0]))["params"]["content"] == "Private"
            finally:
                await _close_sessions(harness, [phone, peer])

        asyncio.run(run())

    def test_should_not_call_a_phone_revoked_while_credentials_are_unreadable(
        self, tmp_path: pathlib.Path
    ) -> None:
        harness = _build_rpc_harness(tmp_path)
        (tmp_path / "secrets.json").write_text("{", encoding="utf-8")

        with pytest.raises(relay_domain.SessionAdmissionUnavailableError):
            harness.handler.admit(
                relay_domain.AppConnectSignal(
                    "opening", harness.keypair.mailbox_id, "phone-a"
                )
            )

    def test_should_refuse_a_handshake_when_revoked_while_waiting_for_the_device(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def run() -> None:
            harness = _build_rpc_harness(tmp_path)
            phone, plugin = _make_channel_pair()
            signal = relay_domain.AppConnectSignal(
                "opening", harness.keypair.mailbox_id, "phone-a"
            )
            session = harness.handler.admit(signal)
            assert session is not None
            task = asyncio.create_task(session(plugin))
            cipher = noiseprotocol_adapter.NoiseProtocolCipherFactory().create(
                noise_domain.NoiseHandshakeConfig(
                    role=noise_domain.NoiseRole.INITIATOR,
                    psk=_PHONE_A_PSK,
                    remote_static_public_key=harness.keypair.public_key,
                )
            )
            try:
                async with asyncio.timeout(2):
                    await plugin.receiving.wait()
                    _device_store(tmp_path).revoke_device("phone-a")
                    with pytest.raises(noise_domain.NoiseHandshakeFailedError):
                        await noise_domain.perform_initiator_handshake(phone, cipher)
            finally:
                await phone.close()
                await _close_sessions(harness, [(None, task)])

        asyncio.run(run())

    def test_should_only_dispatch_an_ordered_complete_upload_in_its_own_session(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="first"
            )
            peer = await _connect_client(
                harness, psk=_PHONE_B_PSK, device_id="phone-b", session_id="peer"
            )
            unpaired = await _connect_client(
                harness, psk=harness.pairing_psk, device_id=None, session_id="pairing"
            )
            chunk = {"client_message_id": "upload", "offset": 0, "data": b"abc"}
            params = {
                "conversation_id": "thread",
                "client_message_id": "upload",
                "text": "",
                "attachments": [
                    {
                        "name": "photo.jpg",
                        "mime_type": "image/jpeg",
                        "size_bytes": 4,
                        "sha256": hashlib.sha256(b"abcd").hexdigest(),
                        "inline_image": True,
                    }
                ],
            }

            try:
                refused = await _request(unpaired[0], "upload_chunk", chunk)
                assert refused["error"]["data"]["reason"] == "unauthorized"
                first = await _request(phone[0], "upload_chunk", chunk)
                assert first["result"] == {"next_offset": 3}
                for invalid in (
                    dict(chunk, offset=1),
                    dict(chunk, offset=4),
                    dict(chunk, offset=3, client_message_id="other"),
                    dict(chunk, offset=3, data="ZA=="),
                    dict(chunk, offset=attachments.MAX_BYTES - 1),
                ):
                    bad = await _request(phone[0], "upload_chunk", invalid)
                    assert bad["error"]["data"]["reason"] == "invalid_params"
                incomplete = await _request(phone[0], "send", params)
                assert incomplete["error"]["data"]["reason"] == "invalid_params"
                tail = dict(chunk, offset=3, data=b"d")
                last = await _request(phone[0], "upload_chunk", tail)
                assert last["result"] == {"next_offset": 4}
                stolen = await _request(peer[0], "send", params)
                assert stolen["error"]["data"]["reason"] == "invalid_params"
                assert harness.dispatcher.messages == []
                event = await _request(phone[0], "send", params)
                assert event["method"] == "message"
                assert event["params"]["attachments"] == [
                    {
                        "id": "1" * 32,
                        "name": "photo.jpg",
                        "mime_type": "image/jpeg",
                        "size_bytes": 4,
                        "inline_image": True,
                    }
                ]
                assert (await _recv_json(phone[0]))["result"]["deduplicated"] is False
                assert harness.dispatcher.messages[0].attachments == (
                    attachments.Upload(
                        "photo.jpg", "image/jpeg", b"abcd", inline_image=True
                    ),
                )
                part = await _request(
                    phone[0], "get_attachment", {"id": "1" * 32, "offset": 2}
                )
                assert part["result"] == {
                    "data": b"cd",
                    "file_sha256": hashlib.sha256(b"abcd").hexdigest(),
                }
                replay = await _request(phone[0], "send", params)
                assert replay["error"]["data"]["reason"] == "invalid_params"
            finally:
                await _close_sessions(harness, [phone, peer, unpaired])

        asyncio.run(asyncio.wait_for(_scenario(), timeout=5))

    def test_should_continue_an_interrupted_upload_on_the_next_connection(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            phone, task = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="first"
            )
            first = await _request(phone, "upload_chunk", _upload_chunk(0, b"abc"))
            assert first["result"] == {"next_offset": 3}
            await phone.close()
            await task
            again = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="second"
            )
            peer = await _connect_client(
                harness, psk=_PHONE_B_PSK, device_id="phone-b", session_id="peer"
            )
            try:
                assert await _upload_offset(peer[0], "upload") == 0
                assert await _upload_offset(again[0], "other") == 0
                assert await _upload_offset(again[0], "upload") == 3
                await _request(again[0], "upload_chunk", _upload_chunk(3, b"d"))
                await _request(again[0], "send", _staged_send(b"abcd"))
                assert harness.dispatcher.messages[0].attachments == (
                    attachments.Upload("photo.jpg", "image/jpeg", b"abcd"),
                )
            finally:
                await _close_sessions(harness, [again, peer])

        asyncio.run(asyncio.wait_for(_scenario(), timeout=5))

    def test_should_keep_an_upload_when_hermes_could_not_take_the_message(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="first"
            )
            try:
                await _request(phone[0], "upload_chunk", _upload_chunk(0, b"abc"))
                harness.dispatcher.fail_unavailable = True
                refused = await _request(phone[0], "send", _staged_send(b"abc"))
                assert refused["error"]["data"]["reason"] == "gateway_unavailable"
                assert await _upload_offset(phone[0], "upload") == 3
                harness.dispatcher.fail_unavailable = False
                await _request(phone[0], "send", _staged_send(b"abc"))
                await _recv_json(phone[0])
                assert await _upload_offset(phone[0], "upload") == 0
            finally:
                await _close_sessions(harness, [phone])

        asyncio.run(asyncio.wait_for(_scenario(), timeout=5))

    def test_should_refuse_a_damaged_upload_and_ask_for_it_again(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="first"
            )
            try:
                await _request(phone[0], "upload_chunk", _upload_chunk(0, b"abX"))
                refused = await _request(phone[0], "send", _staged_send(b"abc"))
                assert refused["error"]["data"]["reason"] == "gateway_unavailable"
                assert harness.dispatcher.messages == []
                assert await _upload_offset(phone[0], "upload") == 0
            finally:
                await _close_sessions(harness, [phone])

        asyncio.run(asyncio.wait_for(_scenario(), timeout=5))

    def test_should_drop_an_unfinished_upload_when_the_phone_is_revoked(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            phone, task = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="first"
            )
            device = harness.devices.get_device("phone-a")
            assert device is not None
            await _request(phone, "upload_chunk", _upload_chunk(0, b"abc"))
            harness.devices.revoke_device("phone-a")
            await task
            harness.devices.add_device(device)
            again = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="second"
            )
            try:
                assert await _upload_offset(again[0], "upload") == 0
            finally:
                await _close_sessions(harness, [again])

        asyncio.run(asyncio.wait_for(_scenario(), timeout=5))

    def test_should_share_files_only_with_paired_devices_until_deletion(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="first"
            )
            peer = await _connect_client(
                harness, psk=_PHONE_B_PSK, device_id="phone-b", session_id="peer"
            )
            unpaired = await _connect_client(
                harness, psk=harness.pairing_psk, device_id=None, session_id="pairing"
            )
            params = {
                "conversation_id": "thread",
                "client_message_id": "upload",
                "text": "",
                "attachments": [
                    {
                        "name": "東京.txt",
                        "mime_type": "text/plain",
                        "size_bytes": 3,
                        "inline_image": False,
                    }
                ],
                "data": b"abc",
            }
            metadata = {
                "name": "東京.txt",
                "mime_type": "text/plain",
                "id": "1" * 32,
                "size_bytes": 3,
            }
            expected = {
                "conversation_id": "thread",
                "client_message_id": "upload",
                "attachments": [metadata],
            }
            send = message_codec.encode(
                jsonrpcclient.request("send", params=params, id=1)
            )
            download = jsonrpcclient.request_json(
                "get_attachment", params={"id": "1" * 32}, id=2
            ).encode()
            try:
                harness.dispatcher.fail_unavailable = True
                await phone[0].send_message(send)
                assert (await _recv_json(phone[0]))["error"]["data"][
                    "reason"
                ] == "gateway_unavailable"
                await phone[0].send_message(download)
                assert (await _recv_json(phone[0]))["error"]["data"][
                    "reason"
                ] == "not_found"
                harness.dispatcher.fail_unavailable = False
                await phone[0].send_message(send)
                event = {
                    "jsonrpc": "2.0",
                    "method": "message",
                    "params": dict(
                        expected,
                        content="",
                        role="user",
                        timestamp_ms=_FIXED_TIME_MS,
                        message_id=1,
                    ),
                }
                assert await _recv_json(phone[0]) == event
                assert await _recv_json(peer[0]) == event
                assert (await _recv_json(phone[0]))["result"] == dict(
                    expected, deduplicated=False
                )
                harness.dedup_store.prune_older_than(_FIXED_TIME + dt.timedelta(days=8))
                await phone[0].send_message(send)
                assert (await _recv_json(phone[0]))["result"] == dict(
                    expected, deduplicated=True
                )
                assert [m.attachments for m in harness.dispatcher.messages] == [
                    (attachments.Upload("東京.txt", "text/plain", b"abc"),)
                ]
                await peer[0].send_message(download)
                assert (await _recv_json(peer[0]))["result"] == {
                    "data": b"abc",
                    "file_sha256": hashlib.sha256(b"abc").hexdigest(),
                }
                await unpaired[0].send_message(download)
                assert (await _recv_json(unpaired[0]))["error"]["data"][
                    "reason"
                ] == "unauthorized"
                harness.chat_service.clear_conversation_state("thread")
                await peer[0].send_message(download)
                assert (await _recv_json(peer[0]))["error"]["data"][
                    "reason"
                ] == "not_found"
            finally:
                await _close_sessions(harness, [phone, peer, unpaired])

        asyncio.run(asyncio.wait_for(_scenario(), timeout=5))

    @pytest.mark.parametrize(
        "invalid",
        [
            {"name": "../file"},
            {"name": "a\\b"},
            {"name": "x\x00y"},
            {"name": ".secret"},
            {"name": "文" * 86},
            {"mime_type": "not a type"},
            {"size_bytes": 0},
            {"size_bytes": 5},
            {"size_bytes": 7},
            {"path": "/etc/passwd"},
        ],
    )
    def test_should_reject_unsafe_uploads_without_echoing_payload_or_dispatching(
        self, tmp_path: pathlib.Path, invalid: dict[str, str | int]
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="first"
            )
            upload = {
                "name": "private.txt",
                "mime_type": "text/plain",
                "size_bytes": 6,
                "inline_image": False,
                **invalid,
            }
            try:
                await phone[0].send_message(
                    message_codec.encode(
                        jsonrpcclient.request(
                            "send",
                            params={
                                "conversation_id": "thread",
                                "client_message_id": "upload",
                                "text": "caption",
                                "attachments": [upload],
                                "data": b"secret",
                            },
                            id=1,
                        )
                    )
                )
                response = await _recv_json(phone[0])
                assert response["error"]["data"]["reason"] == "invalid_params"
                assert "secret" not in str(response)
                assert "private.txt" not in str(response)
                assert harness.dispatcher.messages == []
            finally:
                await _close_sessions(harness, [phone])

        asyncio.run(asyncio.wait_for(_scenario(), timeout=5))

    def test_should_share_read_and_reply_state_and_retry_failed_dispatch(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            first = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="sess-a"
            )
            second = await _connect_client(
                harness, psk=_PHONE_B_PSK, device_id="phone-b", session_id="sess-b"
            )
            phone, peer = first[0], second[0]

            async def _send(method: str, **params: object) -> None:
                await phone.send_message(
                    jsonrpcclient.request_json(method, params=params, id=1).encode()
                )

            async def _expect_card(expected: dict[str, object]) -> None:
                for device in (phone, peer):
                    assert await _recv_json(device) == {
                        "jsonrpc": "2.0",
                        "method": "inbox",
                        "params": expected,
                    }

            try:
                card = harness.inbox.deliver(
                    title="Résumé", content="第一行\n" + "à" * 40000
                )
                expected: dict[str, object] = {
                    "card_id": card.card_id,
                    "content": card.content,
                    "title": "Résumé",
                    "created_at_ms": _FIXED_TIME_MS,
                    "is_read": False,
                    "conversation_id": None,
                }
                await harness.inbox.publish_arrivals()
                await _expect_card(expected)
                await _send("read_inbox", through_id=card.card_id)
                expected["is_read"] = True
                await _expect_card(expected)
                assert (await _recv_json(phone))["result"] == {
                    "through_id": card.card_id
                }
                params = {
                    "conversation_id": "thread",
                    "client_message_id": "reply",
                    "text": "Explain",
                    "inbox_card_id": card.card_id,
                }
                harness.dispatcher.fail_unavailable = True
                await _send("send", **params)
                assert (await _recv_json(phone))["error"]["code"] == -32004
                harness.dispatcher.fail_unavailable = False
                await _send("send", **params)
                expected["conversation_id"] = "thread"
                await _expect_card(expected)
                for device in (phone, peer):
                    assert (await _recv_json(device))["params"]["content"] == "Explain"
                assert (await _recv_json(phone))["result"]["deduplicated"] is False
                await _send("send", **params)
                assert (await _recv_json(phone))["result"]["deduplicated"] is True
                await _send(
                    "send",
                    **{
                        **params,
                        "conversation_id": "another",
                        "client_message_id": "different",
                    },
                )
                assert (await _recv_json(phone))["error"]["code"] == -32006
                await _send("sync", inbox_revision=0)
                assert (await _recv_json(phone))["result"]["inbox"] == [expected]
                assert [
                    message.reply_to for message in harness.dispatcher.messages
                ] == [dataclasses.replace(card, is_read=True)]
            finally:
                await _close_sessions(harness, [first, second])

        asyncio.run(asyncio.wait_for(_scenario(), timeout=5))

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
                harness.flush_scheduler.close()
                harness.dedup_store.close()

        asyncio.run(_scenario())

    def test_should_catch_up_deltas_on_selection_and_skip_unsupported_hello(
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
            ch_b: noise_domain.NoiseEncryptedChannel | None = None
            task_b: asyncio.Task[None] | None = None
            ch_bad_ver: noise_domain.NoiseEncryptedChannel | None = None
            task_bad_ver: asyncio.Task[None] | None = None
            try:
                assert (await _select_conversation(ch_a, "conv-stream"))["result"] == {}
                await harness.chat_service.on_turn_started(
                    "conv-stream",
                    client_message_id="msg-1",
                )
                turn_start_a = await _recv_json(ch_a)
                assert turn_start_a["params"]["status"] == "started"

                harness.chat_service.on_stream_delta(
                    "conv-stream",
                    "Hello ",
                    turn_id="turn-1",
                )
                harness.chat_service.on_stream_delta(
                    "conv-stream",
                    "world",
                    turn_id="turn-1",
                )
                delta_a = await _recv_json(ch_a)
                assert delta_a == {
                    "jsonrpc": "2.0",
                    "method": rpc_domain.EVENT_DELTA,
                    "params": {
                        "conversation_id": "conv-stream",
                        "delta": "Hello world",
                        "timestamp_ms": chat_domain.datetime_to_epoch_ms(_FIXED_TIME),
                        "reset": False,
                    },
                }

                ch_bad_ver, task_bad_ver = await _connect_client(
                    harness,
                    psk=_PHONE_B_PSK,
                    device_id="phone-b",
                    session_id="sess-bad-ver",
                    handshake_message=b"",
                )
                bad_hello = jsonrpcclient.request_json(
                    rpc_domain.METHOD_HELLO,
                    params={"protocol_version": 999},
                    id="bad-hello",
                )
                await ch_bad_ver.send_message(bad_hello.encode("utf-8"))
                bad_reply = await _recv_json(ch_bad_ver)
                assert (
                    bad_reply["error"]["code"]
                    == jsonrpc_adapter.ERROR_CODE_UNSUPPORTED_PROTOCOL_VERSION
                )

                ch_b, task_b = await _connect_client(
                    harness,
                    psk=_PHONE_B_PSK,
                    device_id="phone-b",
                    session_id="sess-b",
                )
                catchup_turn = await _recv_json(ch_b)
                catchup_delta = await _select_conversation(ch_b, "conv-stream")
                assert catchup_turn["params"]["status"] == "started"
                assert catchup_delta == {
                    "jsonrpc": "2.0",
                    "method": rpc_domain.EVENT_DELTA,
                    "params": {
                        "conversation_id": "conv-stream",
                        "delta": "Hello world",
                        "timestamp_ms": chat_domain.datetime_to_epoch_ms(_FIXED_TIME),
                        "reset": True,
                    },
                }

                assert (await _recv_json(ch_b))["result"] == {}
                harness.chat_service.on_stream_delta(
                    "conv-stream",
                    "!",
                    turn_id="turn-1",
                )
                live_a = await _recv_json(ch_a)
                live_b = await _recv_json(ch_b)
                assert live_a["params"]["delta"] == "!"
                assert live_a["params"]["reset"] is False
                assert live_b == live_a
            finally:
                await _close_sessions(
                    harness,
                    [(ch_a, task_a), (ch_b, task_b), (ch_bad_ver, task_bad_ver)],
                )

        asyncio.run(_scenario())

    def test_should_stop_active_conversation_over_noise_rpc(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            ch_b, task_b = await _connect_client(
                harness,
                psk=_PHONE_B_PSK,
                device_id="phone-b",
                session_id="sess-b",
            )
            try:
                await harness.chat_service.on_turn_started(
                    "conv-stream",
                    client_message_id="msg-1",
                )
                turn_start = await _recv_json(ch_b)
                assert turn_start["params"]["status"] == "started"

                stop_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_STOP,
                    params={"conversation_id": "conv-stream"},
                    id=10,
                )
                await ch_b.send_message(stop_req.encode("utf-8"))
                stop_reply = await _recv_json(ch_b)
                assert stop_reply["result"] == {
                    "conversation_id": "conv-stream",
                    "stopped": True,
                }
                assert harness.dispatcher.stopped == [
                    (
                        "conv-stream",
                        chat_domain.AuthenticatedSender(
                            device_id="phone-b",
                            device_name="Phone B",
                        ),
                    ),
                ]
            finally:
                await _close_sessions(harness, [(ch_b, task_b)])

        asyncio.run(_scenario())

    def test_should_broadcast_failed_turn_event_with_error_over_noise_rpc(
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
            try:
                await harness.chat_service.on_turn_started(
                    "conv-fail",
                    client_message_id="msg-fail",
                )
                start_event = await _recv_json(ch_a)
                assert start_event["params"]["status"] == "started"

                harness.chat_service.on_api_request_error(
                    "conv-fail",
                    chat_domain.TurnFailure(
                        source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                        message="HTTP 500: upstream model failure",
                        reason="server_error",
                        status_code=500,
                        retryable=False,
                        turn_id="turn-fail-1",
                        api_call_count=1,
                    ),
                )
                await harness.chat_service.on_assistant_reply(
                    "conv-fail",
                    "⚠️ Upstream model failed. Your request was not processed.",
                    reply_to_client_message_id="msg-fail",
                )
                msg_event = await _recv_json(ch_a)
                assert msg_event == {
                    "jsonrpc": "2.0",
                    "method": rpc_domain.EVENT_MESSAGE,
                    "params": {
                        "conversation_id": "conv-fail",
                        "role": "assistant",
                        "content": (
                            "⚠️ Upstream model failed. Your request was not processed."
                        ),
                        "timestamp_ms": chat_domain.datetime_to_epoch_ms(_FIXED_TIME),
                        "message_id": 1,
                        "activity": {"steps": []},
                        "client_message_id": None,
                    },
                }

                await harness.chat_service.on_turn_completed(
                    "conv-fail",
                    chat_domain.TurnStatus.FINISHED,
                    client_message_id="msg-fail",
                )
                turn_end = await _recv_json(ch_a)
                assert turn_end == {
                    "jsonrpc": "2.0",
                    "method": rpc_domain.EVENT_TURN,
                    "params": {
                        "conversation_id": "conv-fail",
                        "status": "failed",
                        "timestamp_ms": chat_domain.datetime_to_epoch_ms(_FIXED_TIME),
                        "client_message_id": "msg-fail",
                        "error": "HTTP 500: upstream model failure",
                    },
                }
            finally:
                await _close_sessions(harness, [(ch_a, task_a)])

        asyncio.run(_scenario())

    def test_should_reject_unpaired_invalid_and_unavailable_stop_calls(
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
                    rpc_domain.METHOD_STOP,
                    params={"conversation_id": "conv-1"},
                    id=1,
                )
                await ch_unpaired.send_message(unpaired_req.encode("utf-8"))
                unpaired_reply = await _recv_json(ch_unpaired)
                assert (
                    unpaired_reply["error"]["code"]
                    == jsonrpc_adapter.ERROR_CODE_UNAUTHORIZED
                )

                bad_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_STOP,
                    params={"conversation_id": "inbox"},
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
                    rpc_domain.METHOD_STOP,
                    params={"conversation_id": "conv-1"},
                    id=3,
                )
                await ch_paired.send_message(unavail_req.encode("utf-8"))
                unavail_reply = await _recv_json(ch_paired)
                assert (
                    unavail_reply["error"]["code"]
                    == jsonrpc_adapter.ERROR_CODE_GATEWAY_UNAVAILABLE
                )
            finally:
                await ch_unpaired.close()
                await ch_paired.close()
                await asyncio.gather(task_unpaired, task_paired)
                harness.conversation_service.close()
                harness.chat_service.close()
                harness.flush_scheduler.close()
                harness.dedup_store.close()

        asyncio.run(_scenario())

    def test_should_sync_rename_delete_and_broadcast_conversation_events(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            harness.conversation_store.items["conv-1"] = (
                conversations.ConversationSummary(
                    conversation_id="conv-1",
                    title="Initial Title",
                    title_source=conversations.TitleSource.DERIVED,
                    latest_message_id=10,
                    created_at_ms=1_700_000_000_000,
                    updated_at_ms=1_700_000_005_000,
                )
            )
            harness.conversation_store.items["conv-2"] = (
                conversations.ConversationSummary(
                    conversation_id="conv-2",
                    title="Other Chat",
                    title_source=conversations.TitleSource.LLM,
                    latest_message_id=20,
                    latest_message_preview="Ready for pickup",
                    created_at_ms=1_700_000_001_000,
                    updated_at_ms=1_700_000_010_000,
                )
            )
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
                for ch in (ch_a, ch_b):
                    hello_req = jsonrpcclient.request_json(
                        rpc_domain.METHOD_HELLO,
                        params={"protocol_version": rpc_domain.PROTOCOL_VERSION},
                        id=1,
                    )
                    await ch.send_message(hello_req.encode("utf-8"))
                    assert (await _recv_json(ch))["result"][
                        "protocol_version"
                    ] == rpc_domain.PROTOCOL_VERSION

                sync_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_SYNC,
                    params={"inbox_revision": 0},
                    id=2,
                )
                await ch_a.send_message(sync_req.encode("utf-8"))
                sync_reply = await _recv_json(ch_a)
                assert sync_reply["result"] == {
                    "conversation_cursor": "test:1",
                    "inbox_revision": 0,
                    "reset_conversations": True,
                    "deleted_conversation_ids": [],
                    "closed_prompt_ids": [],
                    "conversations": [
                        {
                            "conversation_id": "conv-2",
                            "title": "Other Chat",
                            "title_source": "llm",
                            "latest_message_id": 20,
                            "latest_message_preview": "Ready for pickup",
                            "created_at_ms": 1_700_000_001_000,
                            "updated_at_ms": 1_700_000_010_000,
                        },
                        {
                            "conversation_id": "conv-1",
                            "title": "Initial Title",
                            "title_source": "derived",
                            "latest_message_id": 10,
                            "latest_message_preview": None,
                            "created_at_ms": 1_700_000_000_000,
                            "updated_at_ms": 1_700_000_005_000,
                        },
                    ],
                    "prompts": [],
                    "inbox": [],
                }

                rename_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_RENAME,
                    params={"conversation_id": "conv-1", "title": "NAS Backups 🚀"},
                    id=3,
                )
                await ch_a.send_message(rename_req.encode("utf-8"))
                a_frames = [await _recv_json(ch_a), await _recv_json(ch_a)]
                a_result = next(frame for frame in a_frames if "result" in frame)
                a_event = next(frame for frame in a_frames if "method" in frame)
                b_event = await _recv_json(ch_b)
                assert a_result["result"] == {
                    "conversation_id": "conv-1",
                    "title": "NAS Backups 🚀",
                    "title_source": "user",
                }
                assert a_event["method"] == rpc_domain.EVENT_CONVERSATION
                assert a_event["params"]["action"] == "updated"
                assert a_event["params"]["title"] == "NAS Backups 🚀"
                assert a_event["params"]["title_source"] == "user"
                assert b_event == a_event

                await harness.conversation_service.read_conversation("conv-1", 10)
                await harness.conversation_service.read_conversation("conv-2", 19)
                for channel in (ch_a, ch_b):
                    assert (await _recv_json(channel))["params"]["through_id"] == 10
                    assert (await _recv_json(channel))["params"]["through_id"] == 19
                original = harness.conversation_store.items["conv-1"]
                delete_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_DELETE,
                    params={"conversation_id": "conv-1"},
                    id=4,
                )
                await ch_a.send_message(delete_req.encode("utf-8"))
                del_frames = [await _recv_json(ch_a), await _recv_json(ch_a)]
                del_result = next(frame for frame in del_frames if "result" in frame)
                del_event = next(frame for frame in del_frames if "method" in frame)
                b_del_event = await _recv_json(ch_b)
                assert del_result["result"] == {
                    "conversation_id": "conv-1",
                    "deleted": True,
                }
                assert del_event["method"] == rpc_domain.EVENT_CONVERSATION
                assert del_event["params"]["action"] == "deleted"
                assert del_event["params"]["conversation_id"] == "conv-1"
                assert b_del_event == del_event

                harness.conversation_store.items["conv-1"] = original
                restored = await _request(ch_b, "sync", {"inbox_revision": 0})
                assert {
                    item["conversation_id"]: item.get("last_read_message_id")
                    for item in restored["result"]["conversations"]
                } == {"conv-1": None, "conv-2": 19}
            finally:
                harness.conversation_service.close()
                await _close_sessions(harness, [(ch_a, task_a), (ch_b, task_b)])

        asyncio.run(_scenario())

    def test_should_return_not_found_and_conflict_errors_on_rename(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            harness.conversation_store.items["conv-1"] = (
                conversations.ConversationSummary(
                    conversation_id="conv-1",
                    title="First",
                    title_source=conversations.TitleSource.DERIVED,
                    latest_message_id=1,
                    created_at_ms=1_700_000_000_000,
                    updated_at_ms=1_700_000_000_000,
                )
            )
            harness.conversation_store.items["conv-2"] = (
                conversations.ConversationSummary(
                    conversation_id="conv-2",
                    title="Taken Title",
                    title_source=conversations.TitleSource.LLM,
                    latest_message_id=2,
                    created_at_ms=1_700_000_000_000,
                    updated_at_ms=1_700_000_000_000,
                )
            )
            ch_a, task_a = await _connect_client(
                harness,
                psk=_PHONE_A_PSK,
                device_id="phone-a",
                session_id="sess-err",
            )
            try:
                conflict_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_RENAME,
                    params={"conversation_id": "conv-1", "title": "Taken Title"},
                    id=1,
                )
                await ch_a.send_message(conflict_req.encode("utf-8"))
                conflict_reply = await _recv_json(ch_a)
                assert (
                    conflict_reply["error"]["code"]
                    == jsonrpc_adapter.ERROR_CODE_CONFLICT
                )
                assert (
                    conflict_reply["error"]["data"]["reason"]
                    == wire_models.REASON_CONFLICT
                )

                missing_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_RENAME,
                    params={"conversation_id": "conv-missing", "title": "Valid"},
                    id=2,
                )
                await ch_a.send_message(missing_req.encode("utf-8"))
                missing_reply = await _recv_json(ch_a)
                assert (
                    missing_reply["error"]["code"]
                    == jsonrpc_adapter.ERROR_CODE_NOT_FOUND
                )
                assert (
                    missing_reply["error"]["data"]["reason"]
                    == wire_models.REASON_NOT_FOUND
                )
            finally:
                harness.conversation_service.close()
                await _close_sessions(harness, [(ch_a, task_a)])

        asyncio.run(_scenario())

    def test_should_reject_unpaired_sync_rename_and_delete_calls(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            ch_unpaired, task_unpaired = await _connect_client(
                harness,
                psk=harness.pairing_psk,
                device_id=None,
                session_id="sess-unpaired-conv",
            )
            try:
                requests = [
                    jsonrpcclient.request_json(
                        rpc_domain.METHOD_SYNC, params={"inbox_revision": 0}, id=1
                    ),
                    jsonrpcclient.request_json(
                        rpc_domain.METHOD_READ_CONVERSATION,
                        params={"conversation_id": "conv-1", "through_id": 10},
                        id=5,
                    ),
                    jsonrpcclient.request_json(
                        rpc_domain.METHOD_RENAME,
                        params={"conversation_id": "conv-1", "title": "X"},
                        id=2,
                    ),
                    jsonrpcclient.request_json(
                        rpc_domain.METHOD_DELETE,
                        params={"conversation_id": "conv-1"},
                        id=3,
                    ),
                    jsonrpcclient.request_json(
                        rpc_domain.METHOD_HISTORY,
                        params={"conversation_id": "conv-1"},
                        id=4,
                    ),
                    jsonrpcclient.request_json(
                        rpc_domain.METHOD_SEARCH, params={"query": "x"}, id=6
                    ),
                ]
                for payload in requests:
                    await ch_unpaired.send_message(payload.encode("utf-8"))
                    reply = await _recv_json(ch_unpaired)
                    assert (
                        reply["error"]["code"]
                        == jsonrpc_adapter.ERROR_CODE_UNAUTHORIZED
                    )
            finally:
                harness.conversation_service.close()
                await _close_sessions(harness, [(ch_unpaired, task_unpaired)])

        asyncio.run(_scenario())

    def test_should_serve_search_matches_over_noise(
        self, tmp_path: pathlib.Path
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            harness.history_store.save(
                chat_domain.ChatMessageEvent(
                    "lease",
                    chat_domain.MessageRole.USER,
                    "How much notice do I owe? 🇵🇹",
                    1_700_000_001_000,
                )
            )
            phone = await _connect_client(
                harness, psk=_PHONE_A_PSK, device_id="phone-a", session_id="search"
            )
            try:
                reply = await _request(
                    phone[0], rpc_domain.METHOD_SEARCH, {"query": "notic"}
                )
                assert reply["result"] == {
                    "matches": [
                        {
                            "conversation_id": "lease",
                            "message_id": 1,
                            "role": "user",
                            "timestamp_ms": 1_700_000_001_000,
                            "match_count": 1,
                            "snippet": [
                                {"text": "How much ", "matched": False},
                                {"text": "notice", "matched": True},
                                {"text": " do I owe? 🇵🇹", "matched": False},
                            ],
                        }
                    ]
                }
            finally:
                harness.conversation_service.close()
                await _close_sessions(harness, [phone])

        asyncio.run(_scenario())

    def test_should_serve_history_pages_fingerprints_deltas_and_errors_over_noise(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            large_text = "x" * 70_000
            messages = (
                history.HistoryMessage(
                    message_id=1,
                    role=chat_domain.MessageRole.USER,
                    content="first 🇵🇹",
                    timestamp_ms=1_700_000_001_000,
                    client_message_id="c1",
                ),
                history.HistoryMessage(
                    message_id=2,
                    role=chat_domain.MessageRole.ASSISTANT,
                    content=large_text,
                    timestamp_ms=1_700_000_002_000,
                ),
                history.HistoryMessage(
                    message_id=3,
                    role=chat_domain.MessageRole.USER,
                    content="latest",
                    timestamp_ms=1_700_000_003_000,
                    client_message_id="c2",
                ),
            )
            for item in messages:
                harness.history_store.save(
                    chat_domain.ChatMessageEvent(
                        "conv-hist",
                        item.role,
                        item.content,
                        item.timestamp_ms,
                        client_message_id=item.client_message_id,
                    )
                )
            ch_a, task_a = await _connect_client(
                harness,
                psk=_PHONE_A_PSK,
                device_id="phone-a",
                session_id="sess-hist",
            )
            try:
                newest_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_HISTORY,
                    params={"conversation_id": "conv-hist", "limit": 2},
                    id=1,
                )
                await ch_a.send_message(newest_req.encode("utf-8"))
                newest_reply = await _recv_json(ch_a)
                expected_fp = history.compute_page_fingerprint(messages[1:3])
                assert newest_reply["result"] == {
                    "conversation_id": "conv-hist",
                    "messages": [
                        {
                            "message_id": 2,
                            "role": "assistant",
                            "content": large_text,
                            "timestamp_ms": 1_700_000_002_000,
                            "client_message_id": None,
                            "steps": [],
                        },
                        {
                            "message_id": 3,
                            "role": "user",
                            "content": "latest",
                            "timestamp_ms": 1_700_000_003_000,
                            "client_message_id": "c2",
                            "steps": [],
                        },
                    ],
                    "has_more": True,
                    "unchanged": False,
                    "fingerprint": expected_fp,
                }

                unchanged_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_HISTORY,
                    params={
                        "conversation_id": "conv-hist",
                        "limit": 2,
                        "fingerprint": expected_fp,
                    },
                    id=2,
                )
                await ch_a.send_message(unchanged_req.encode("utf-8"))
                unchanged_reply = await _recv_json(ch_a)
                assert unchanged_reply["result"] == {
                    "conversation_id": "conv-hist",
                    "messages": [],
                    "has_more": True,
                    "unchanged": True,
                    "fingerprint": expected_fp,
                }

                delta_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_HISTORY,
                    params={"conversation_id": "conv-hist", "after_id": 2},
                    id=3,
                )
                await ch_a.send_message(delta_req.encode("utf-8"))
                delta_reply = await _recv_json(ch_a)
                assert delta_reply["result"]["messages"] == [
                    {
                        "message_id": 3,
                        "role": "user",
                        "content": "latest",
                        "timestamp_ms": 1_700_000_003_000,
                        "client_message_id": "c2",
                        "steps": [],
                    },
                ]
                assert delta_reply["result"]["has_more"] is False
                assert delta_reply["result"]["unchanged"] is False

                missing_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_HISTORY,
                    params={"conversation_id": "conv-missing"},
                    id=4,
                )
                await ch_a.send_message(missing_req.encode("utf-8"))
                missing_reply = await _recv_json(ch_a)
                assert (
                    missing_reply["error"]["code"]
                    == jsonrpc_adapter.ERROR_CODE_NOT_FOUND
                )
                assert (
                    missing_reply["error"]["data"]["reason"]
                    == wire_models.REASON_NOT_FOUND
                )

                bad_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_HISTORY,
                    params={
                        "conversation_id": "conv-hist",
                        "after_id": 1,
                        "before_id": 3,
                    },
                    id=5,
                )
                await ch_a.send_message(bad_req.encode("utf-8"))
                bad_reply = await _recv_json(ch_a)
                assert (
                    bad_reply["error"]["code"]
                    == jsonrpc_adapter.JSONRPC_INVALID_PARAMS_CODE
                )
            finally:
                harness.conversation_service.close()
                await _close_sessions(harness, [(ch_a, task_a)])

        asyncio.run(_scenario())

    def test_should_broadcast_step_events_catch_up_mid_turn_and_return_history_steps(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            harness = _build_rpc_harness(tmp_path)
            ch_a, task_a = await _connect_client(
                harness,
                psk=_PHONE_A_PSK,
                device_id="phone-a",
                session_id="sess-step-a",
            )
            ch_b = None
            task_b = None
            try:
                assert (await _select_conversation(ch_a, "conv-act"))["result"] == {}
                await harness.chat_service.on_turn_started(
                    "conv-act",
                    client_message_id="c-1",
                )
                turn_evt = await _recv_json(ch_a)
                assert turn_evt["method"] == rpc_domain.EVENT_TURN

                harness.chat_service.on_interim_message(
                    "conv-act",
                    "Checking Italian restaurants.",
                    turn_id="turn-act",
                )
                harness.chat_service.on_tool_start(
                    "conv-act",
                    activity.ToolStartInput(
                        tool_name="web_search",
                        tool_call_id="call-1",
                        arguments='{"query": "pasta"}',
                        turn_id="turn-act",
                    ),
                )
                thought_evt = await _recv_json(ch_a)
                tool_start_evt = await _recv_json(ch_a)
                assert thought_evt["method"] == rpc_domain.EVENT_STEP
                assert thought_evt["params"] == {
                    "conversation_id": "conv-act",
                    "step_id": "thought-turn-act-1",
                    "kind": "thought",
                    "status": "completed",
                    "timestamp_ms": _FIXED_TIME_MS,
                    "duration_ms": None,
                    "text": "Checking Italian restaurants.",
                    "tool_name": None,
                    "arguments": None,
                    "result": None,
                    "error": None,
                }
                assert tool_start_evt["method"] == rpc_domain.EVENT_STEP
                assert tool_start_evt["params"] == {
                    "conversation_id": "conv-act",
                    "step_id": "call-1",
                    "kind": "tool",
                    "status": "running",
                    "timestamp_ms": _FIXED_TIME_MS,
                    "duration_ms": None,
                    "text": None,
                    "tool_name": "web_search",
                    "arguments": '{"query": "pasta"}',
                    "result": None,
                    "error": None,
                }

                ch_b, task_b = await _connect_client(
                    harness,
                    psk=_PHONE_B_PSK,
                    device_id="phone-b",
                    session_id="sess-step-b",
                )
                catchup_turn = await _recv_json(ch_b)
                assert catchup_turn["method"] == rpc_domain.EVENT_TURN
                assert await _select_conversation(ch_b, "conv-act") == {
                    "jsonrpc": "2.0",
                    "method": rpc_domain.EVENT_ACTIVITY,
                    "params": {
                        "steps": [thought_evt["params"], tool_start_evt["params"]]
                    },
                }
                assert await _recv_json(ch_b) == {
                    "jsonrpc": "2.0",
                    "method": rpc_domain.EVENT_DELTA,
                    "params": {
                        "conversation_id": "conv-act",
                        "delta": "",
                        "timestamp_ms": _FIXED_TIME_MS,
                        "reset": True,
                    },
                }
                assert (await _recv_json(ch_b))["result"] == {}

                harness.chat_service.on_tool_finish(
                    "conv-act",
                    activity.ToolFinishInput(
                        tool_name="web_search",
                        tool_call_id="call-1",
                        result='{"results": ["Via Tessa"]}',
                        duration_ms=1200,
                        turn_id="turn-act",
                    ),
                )
                finish_a = await _recv_json(ch_a)
                finish_b = await _recv_json(ch_b)
                assert finish_a == finish_b
                assert finish_a["params"]["status"] == "completed"
                assert finish_a["params"]["duration_ms"] == 1200
                assert finish_a["params"]["result"] == '{"results": ["Via Tessa"]}'

                await harness.chat_service.on_assistant_reply(
                    "conv-act",
                    "Via Tessa has a table.",
                    reply_to_client_message_id="c-1",
                )
                delivered = await _recv_json(ch_a)
                assert delivered == await _recv_json(ch_b)
                hist_req = jsonrpcclient.request_json(
                    rpc_domain.METHOD_HISTORY,
                    params={"conversation_id": "conv-act"},
                    id=7,
                )
                await ch_a.send_message(hist_req.encode("utf-8"))
                hist_reply = await _recv_json(ch_a)
                (reply,) = hist_reply["result"]["messages"]
                assert reply["message_id"] == delivered["params"]["message_id"]
                assert [step["kind"] for step in reply["steps"]] == ["thought", "tool"]
                assert reply["steps"][1:] == [
                    {
                        "step_id": "call-1",
                        "kind": "tool",
                        "status": "completed",
                        "timestamp_ms": _FIXED_TIME_MS,
                        "duration_ms": 1200,
                        "text": None,
                        "tool_name": "web_search",
                        "arguments": '{"query": "pasta"}',
                        "result": '{"results": ["Via Tessa"]}',
                        "error": None,
                    },
                ]
            finally:
                harness.conversation_service.close()
                await _close_sessions(
                    harness,
                    [(ch_a, task_a), (ch_b, task_b)],
                )

        asyncio.run(_scenario())
