from __future__ import annotations

import asyncio
import dataclasses
import datetime as dt
import hashlib
import secrets
from typing import TYPE_CHECKING, Any

import jsonrpcclient
import pytest
from tests.chat import fakes, stubs
from tests.noise import initiator, memory_channel
from tests.rpc import device_client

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
    talk,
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
from apollo_plugin.rpc import (
    contract,
    jsonrpc_adapter,
    message_codec,
    session_handler,
    upload_buffer,
)
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.screen import domain as screen_domain
from apollo_plugin.screen import rpc_adapter as screen_rpc
from apollo_plugin.shared import session_requests
from apollo_plugin.shared.device_platform import DevicePlatform as _Platform
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib
    from collections.abc import AsyncIterator, Awaitable, Callable

_FIXED_TIME = dt.datetime(2026, 12, 11, 18, 0, tzinfo=dt.UTC)
_FIXED_TIME_MS = chat_domain.datetime_to_epoch_ms(_FIXED_TIME)
_DEVICE_A_PSK = bytes([0x11] * 32)
_DEVICE_B_PSK = bytes([0x22] * 32)
_DEVICE_PSKS = {"phone-a": _DEVICE_A_PSK, "phone-b": _DEVICE_B_PSK}
_NOT_HELLO = message_codec.encode(jsonrpcclient.request("unknown", id="unknown"))


@dataclasses.dataclass
class _RpcHarness:
    devices: credentials_domain.SecretsService
    keypair: credentials_domain.KeyPair
    pairing_psk: bytes
    pairing_challenge_id: str
    inbox: inbox_domain.InboxService
    dispatcher: fakes.RecordingDispatcher
    conversation_store: fakes.MemoryConversationStore
    conversation_service: conversations.ConversationService
    history_store: message_store.SqlAlchemyMessageStore
    chat_service: chat_domain.ChatService
    flush_scheduler: event_broadcaster.AsyncioDeltaFlushScheduler
    dedup_store: sqlalchemy_store.SqlAlchemyClientMessageDedupStore
    handler: session_handler.NoiseRpcSessionHandler
    screens: screen_domain.ScreenService
    sessions: list[tuple[noise_domain.NoiseEncryptedChannel, asyncio.Task[None]]] = (
        dataclasses.field(default_factory=list)
    )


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
    choose_emoji: Callable[[str], Awaitable[str | None]] = stubs.UNUSED,
) -> _RpcHarness:
    secrets_service = _device_store(tmp_path)
    keypair = secrets_service.ensure_identity()
    secrets_service.add_device(
        credentials_domain.PairedDevice(
            device_id="phone-a",
            name="Phone A",
            shared_secret=_DEVICE_A_PSK,
            preview_key=bytes([0xA1] * 32),
            paired_at=_FIXED_TIME,
            last_seen_at=_FIXED_TIME,
        ),
    )
    secrets_service.add_device(
        credentials_domain.PairedDevice(
            device_id="phone-b",
            name="Phone B",
            shared_secret=_DEVICE_B_PSK,
            preview_key=bytes([0xB2] * 32),
            paired_at=_FIXED_TIME,
            last_seen_at=_FIXED_TIME,
        ),
    )
    pairing_service = pairing_domain.PairingService(
        secrets_service=secrets_service,
        token_store=pairing_file_store.FilePairingTokenStore(tmp_path / "pairing.json"),
        clock=lambda: _FIXED_TIME,
        random_bytes=secrets.token_bytes,
        relay_resolver=lambda: relay_domain.RelayConfig("wss://relay.example.com"),
    )
    pairing_session = pairing_service.create_pairing_session()
    engine = sqlalchemy_db.create_sqlite_engine(tmp_path / "apollo.db")
    sqlalchemy_db.initialize_schema(engine, now_ms=lambda: 0)
    dedup_store = sqlalchemy_store.SqlAlchemyClientMessageDedupStore(engine)
    hub = event_broadcaster.SessionEventHub()
    index = sync_adapter.ConversationIndex("test")
    publisher = event_broadcaster.RpcChatEventPublisher(
        hub, invalidate=index.invalidate
    )
    flush_scheduler = event_broadcaster.AsyncioDeltaFlushScheduler()
    dispatcher = fakes.RecordingDispatcher()
    conversation_store = fakes.MemoryConversationStore()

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
            ),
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
    hub.add_observer(screens, lambda shown: shown.screen_conversation_id)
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
        ),
    )

    uploads = upload_buffer.UploadStore(flush_scheduler)

    def _build_server(
        context: rpc_domain.RpcSessionContext,
        channel: rpc_domain.EncryptedMessageChannel,
    ) -> rpc_domain.RpcSessionServer:
        device = context.authenticated_device
        if device is None:
            return jsonrpc_adapter.JsonRpcNoiseSession(
                channel, rpc_domain.RpcHandlers(pair=context.pair)
            )
        chat = rpc_adapter.ChatRpcAdapter(
            chat_service=chat_service,
            sender=chat_domain.AuthenticatedSender(
                device_id=device.device_id, device_name=device.device_name
            ),
        )
        sync = sync_adapter.SyncSession(
            index=index,
            service=conversation_service,
            inbox=inbox,
            prompts=lambda: (),
        )
        return jsonrpc_adapter.JsonRpcNoiseSession(
            channel,
            rpc_domain.RpcHandlers(
                send=chat.handle_send,
                get_attachment=chat.handle_get_attachment,
                stop=chat.handle_stop,
                cancel_queued=chat.handle_cancel_queued,
                add_spoken_lines=chat.handle_add_spoken_lines,
                sync=sync.handle_sync,
                read_conversation=conv_adapter.handle_read_conversation,
                rename=conv_adapter.handle_rename,
                delete=conv_adapter.handle_delete,
                history=history_adapter.handle_history,
                search=search_adapter.handle_search,
                read_inbox=inbox_rpc.InboxRpcAdapter(inbox).handle_read_inbox,
                share_screen=screen_rpc.ScreenRpcAdapter(screens).handle_share_screen,
            ),
            event_observer=hub,
            uploads=uploads.connect(device.device_id),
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
    device_id: str | None,
    session_id: str | None = None,
    first_message: bytes = device_client.HELLO,
) -> tuple[noise_domain.NoiseEncryptedChannel, asyncio.Task[None]]:
    mailbox_id = harness.keypair.mailbox_id
    if session_id is None:
        session_id = f"session-{device_id}"
    channel, _, serving = await device_client.connect(
        harness.handler,
        relay_domain.ChallengeConnectSignal(
            session_id, mailbox_id, harness.pairing_challenge_id
        )
        if device_id is None
        else relay_domain.DeviceConnectSignal(session_id, mailbox_id, device_id),
        psk=harness.pairing_psk if device_id is None else _DEVICE_PSKS[device_id],
        public_key=harness.keypair.public_key,
        first_message=first_message,
    )
    harness.sessions.append((channel, serving))
    return channel, serving


async def _close(harness: _RpcHarness) -> None:
    harness.conversation_service.close()
    for channel, _ in harness.sessions:
        await channel.close()
    await asyncio.gather(*(serving for _, serving in harness.sessions))
    harness.chat_service.close()
    harness.flush_scheduler.close()
    harness.dedup_store.close()


@pytest.fixture
async def harness(tmp_path: pathlib.Path) -> AsyncIterator[_RpcHarness]:
    harness = _build_rpc_harness(tmp_path)
    yield harness
    async with asyncio.timeout(5):
        await _close(harness)


class TestIncrementalSync:
    async def test_should_keep_a_stable_summary_snapshot_while_other_devices_sync(
        self, harness: _RpcHarness
    ) -> None:
        store = harness.conversation_store.items
        for key in range(150):
            store[str(key)] = conversations.ConversationSummary(
                str(key), None, key + 1, 100, "Hi", is_title_final=False
            )
        phone, _ = await _connect_client(harness, device_id="phone-a")
        tablet, _ = await _connect_client(harness, device_id="phone-b")
        params = {"inbox_revision": 0}
        first = (await _request(phone, "sync", params))["result"]
        del store["149"]
        await _request(tablet, "sync", params)
        second = (
            await _request(
                phone,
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
                phone,
                "sync",
                {
                    **params,
                    "conversation_cursor": second["conversation_cursor"],
                },
            )
        )["result"]
        assert delta["deleted_conversation_ids"] == ["149"]
        assert delta["conversations"] == []

    async def test_should_return_edits_and_deletions_since_each_devices_cursor(
        self, harness: _RpcHarness
    ) -> None:
        store = harness.conversation_store.items
        for key in ("keep", "rename", "gone"):
            store[key] = conversations.ConversationSummary(
                key, key, 1, 100, "Hi", is_title_final=False
            )
        harness.inbox.deliver(title=None, content="Report")
        phone, _ = await _connect_client(harness, device_id="phone-a")
        tablet, _ = await _connect_client(harness, device_id="phone-b")
        first = (await _request(phone, "sync", {"inbox_revision": 0}))["result"]
        params = {
            "inbox_revision": first["inbox_revision"],
            "conversation_cursor": first["conversation_cursor"],
        }
        store["rename"] = dataclasses.replace(store["rename"], title="Café")
        del store["gone"]
        await harness.inbox.mark_read(1)
        await _recv_json(phone)
        await _recv_json(tablet)
        delta = (await _request(phone, "sync", params))["result"]
        assert delta["reset_conversations"] is False
        assert [item["title"] for item in delta["conversations"]] == ["Café"]
        assert delta["deleted_conversation_ids"] == ["gone"]
        assert delta["inbox"] == [{**first["inbox"][0], "is_read": True}]
        assert (await _request(tablet, "sync", params))["result"] == delta
        latest = {
            "conversation_cursor": delta["conversation_cursor"],
            "inbox_revision": delta["inbox_revision"],
        }
        same = (await _request(phone, "sync", latest))["result"]
        assert same == {
            **delta,
            "conversations": [],
            "inbox": [],
            "deleted_conversation_ids": [],
        }
        reset = (
            await _request(
                phone, "sync", {**latest, "conversation_cursor": "expired:0"}
            )
        )["result"]
        assert reset["reset_conversations"] is True
        assert [item["conversation_id"] for item in reset["conversations"]] == [
            "keep",
            "rename",
        ]
        assert reset["inbox"] == []

    async def test_should_page_escaped_reports_and_resume_after_a_completed_card(
        self, harness: _RpcHarness
    ) -> None:
        report = "𐍈" * 750_000
        harness.inbox.deliver(title="One", content=report)
        harness.inbox.deliver(title="Two", content=report)
        device, _ = await _connect_client(harness, device_id="phone-a")
        first = (await _request(device, "sync", {"inbox_revision": 0}))["result"]
        assert [card["title"] for card in first["inbox"]] == ["One"]
        resume = {
            "inbox_revision": first["inbox_revision"],
            "conversation_cursor": first["conversation_cursor"],
        }
        last = (
            await _request(
                device,
                "sync",
                {**resume, "continuation": first["continuation"]},
            )
        )["result"]
        assert [card["title"] for card in last["inbox"]] == ["Two"]
        assert last["inbox"][0]["content"] == report
        assert "continuation" not in last
        resumed = (await _request(device, "sync", resume))["result"]
        assert resumed == {**last, "reset_conversations": False}
        stale = await _request(
            device, "sync", {**resume, "continuation": first["continuation"]}
        )
        assert stale["error"]["code"] == -32602

    async def test_should_keep_a_single_oversized_card_atomic(
        self, harness: _RpcHarness
    ) -> None:
        report = "𐍈" * 1_400_000
        harness.inbox.deliver(title=None, content=report)
        device, _ = await _connect_client(harness, device_id="phone-a")
        params = {"inbox_revision": 0}
        parts = []
        page = (await _request(device, "sync", params))["result"]
        while "continuation" in page:
            assert page["inbox_revision"] == 0
            parts.append(page["inbox_prefix"])
            params["continuation"] = page["continuation"]
            page = (await _request(device, "sync", params))["result"]
        assert page["inbox_revision"] == 1
        assert "".join(parts) + page["inbox"][0]["content"] == report

    async def test_should_keep_history_in_order_when_a_page_exceeds_the_byte_limit(
        self, harness: _RpcHarness
    ) -> None:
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
        device, _ = await _connect_client(harness, device_id="phone-a")
        for extra, expected in (
            ({"after_id": 1}, messages[0]),
            ({}, messages[1]),
        ):
            result = (
                await _request(
                    device,
                    "history",
                    {"conversation_id": "trip", "limit": 50, **extra},
                )
            )["result"]
            assert result["has_more"] is True
            assert [item["message_id"] for item in result["messages"]] == [
                expected.message_id
            ]


class TestSyncAlongWithTheHandshake:
    @staticmethod
    async def _connect(
        harness: _RpcHarness,
        *,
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
            device_id=device_id,
            session_id="with-sync",
            first_message=message_codec.encode(hello),
        )

    async def test_should_answer_exactly_like_a_sync_request(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            store = harness.conversation_store.items
            store["trip"] = conversations.ConversationSummary(
                "trip", "Café 🚆", 1, 100, "Hi", is_title_final=False
            )
            store["gone"] = conversations.ConversationSummary(
                "gone", "Old", 2, 100, "Hi", is_title_final=False
            )
            harness.inbox.deliver(title=None, content="Report")
            asked, _ = await _connect_client(harness, device_id="phone-b")
            fresh, fresh_ended = await self._connect(harness, inbox_revision=0)
            first = await _recv_json(fresh)
            assert first["method"] == "synced"
            result = first["params"]["result"]
            everything = await _request(asked, "sync", {"inbox_revision": 0})
            assert result == everything["result"]

            position = {
                "inbox_revision": result["inbox_revision"],
                "conversation_cursor": result["conversation_cursor"],
            }
            del store["gone"]
            await fresh.close()
            await fresh_ended
            again, _ = await self._connect(harness, **position)
            changes = (await _recv_json(again))["params"]["result"]
            assert changes["deleted_conversation_ids"] == ["gone"]
            assert changes["conversations"] == []
            assert changes["inbox"] == []

    async def test_should_continue_a_long_sync_with_ordinary_requests(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            for key in range(150):
                harness.conversation_store.items[str(key)] = (
                    conversations.ConversationSummary(
                        str(key), None, key + 1, 100, "Hi", is_title_final=False
                    )
                )
            device, _ = await self._connect(harness, inbox_revision=0)
            first = (await _recv_json(device))["params"]["result"]
            rest = await _request(
                device,
                "sync",
                {"inbox_revision": 0, "continuation": first["continuation"]},
            )
            assert [
                item["conversation_id"]
                for item in first["conversations"] + rest["result"]["conversations"]
            ] == [str(key) for key in range(150)]

    async def test_should_reset_when_the_cursor_is_from_before_a_restart(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            device, _ = await self._connect(
                harness, inbox_revision=0, conversation_cursor="expired:9"
            )
            synced = await _recv_json(device)
            assert synced["params"]["result"]["reset_conversations"] is True

    async def test_should_tell_an_unpaired_device_nothing(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            harness.inbox.deliver(title=None, content="Private")
            unpaired, _ = await self._connect(harness, device_id=None, inbox_revision=0)
            reply = await _request(unpaired, "sync", {"inbox_revision": 0})
            assert reply["error"]["data"]["reason"] == "unauthorized"

    @pytest.mark.parametrize(
        "changes",
        [
            {"version": rpc_domain.PROTOCOL_VERSION - 1, "inbox_revision": 0},
            {"inbox_revision": -1},
            {"inbox_revision": 0, "conversation_cursor": "x" * 129},
        ],
        ids=["old version", "invalid revision", "overlong cursor"],
    )
    async def test_should_not_sync_after_a_refused_hello(
        self, harness: _RpcHarness, changes: dict[str, Any]
    ) -> None:
        async with asyncio.timeout(5):
            device, _ = await self._connect(harness, **changes)
            reply = await _request(
                device, "history", {"conversation_id": "a/b", "limit": 50}
            )
            assert "error" in reply

    async def test_should_tell_someone_replaying_the_first_message_nothing(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            harness.inbox.deliver(title=None, content="Private")
            cipher = initiator.cipher(_DEVICE_A_PSK, harness.keypair.public_key)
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
                device, plugin = memory_channel.channel_pair()
                session = harness.handler.admit(
                    relay_domain.DeviceConnectSignal(
                        session_id, harness.keypair.mailbox_id, "phone-a"
                    )
                )
                assert session is not None
                task = asyncio.create_task(session(plugin))
                await device.send_bytes(first_message)
                frames = [await device.recv_bytes(), await device.recv_bytes()]
                seen.append([frame for frame in frames if frame is not None])
                await device.close()
                await task

            original, replayed = seen
            cipher.read_handshake_message(original[0])
            assert b"Private" not in b"".join(replayed)
            assert set(original).isdisjoint(replayed)
            with pytest.raises(noise_domain.NoiseAuthenticationError):
                cipher.decrypt(replayed[1])


class TestScreenOverNoise:
    async def test_should_keep_a_picture_out_of_chat_and_delete_it_with_the_chat(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            harness.conversation_store.items["trip"] = (
                conversations.ConversationSummary(
                    "trip", "Trip", 1, 200, "Hi", is_title_final=False
                )
            )
            harness.history_store.save(
                chat_domain.ChatMessageEvent(
                    "trip", chat_domain.MessageRole.USER, "What is this?", 100
                )
            )
            device, _ = await _connect_client(harness, device_id="phone-a")
            history_params = {"conversation_id": "trip", "limit": 50}
            sync_params = {"inbox_revision": 0}
            download = {"id": "1" * 32}
            jpeg = b"\xff\xd8\xff" + b"\x00" * (screen_domain.MAX_JPEG_BYTES - 3)
            history_before = await _request(device, "history", history_params)
            sync_before = await _request(device, "sync", sync_params)
            await _request(
                device,
                "visibility",
                {
                    "conversation_id": None,
                    "previews": [],
                    "screen_conversation_id": "trip",
                },
            )
            look = asyncio.create_task(harness.screens.look("trip"))
            assert await _recv_json(device) == {
                "jsonrpc": "2.0",
                "method": "screen_request",
                "params": {"request_id": "look", "conversation_id": "trip"},
            }
            reply = await _request(
                device,
                "share_screen",
                {
                    "request_id": "look",
                    "app": "Café 🚆",
                    "data": jpeg,
                },
            )
            assert reply["result"] == {}
            assert await look == screen_domain.Picture("Café 🚆", "1" * 32, jpeg)

            saved = await _request(device, "get_attachment", download)
            assert saved["result"]["data"] == jpeg[: attachments.CHUNK_BYTES]
            assert await _request(device, "history", history_params) == history_before
            assert await _request(device, "sync", sync_params) == sync_before

            deleted = await _request(device, "delete", {"conversation_id": "trip"})
            assert deleted["params"]["action"] == "deleted"
            assert (await _recv_json(device))["result"] == {}
            missing = await _request(device, "get_attachment", download)
            assert missing["error"]["data"]["reason"] == "not_found"

    @pytest.mark.parametrize(
        ("offer", "passed_on"),
        [
            (
                {"screen_platform": "android", "can_control_android": True},
                (_Platform.ANDROID, True, False, ()),
            ),
            (
                {"screen_platform": "macos"},
                (_Platform.MACOS, False, False, ()),
            ),
            (
                {"screen_platform": "windows"},
                (_Platform.WINDOWS, False, False, ()),
            ),
            (
                {
                    "from_live": True,
                    "call_context": [
                        {"speaker": "user", "text": "Text Ana."},
                        {"speaker": "voice", "text": "Tomorrow?"},
                    ],
                },
                (
                    None,
                    False,
                    True,
                    (
                        live_context.SpokenTurn(live_context.Speaker.USER, "Text Ana."),
                        live_context.SpokenTurn(
                            live_context.Speaker.VOICE, "Tomorrow?"
                        ),
                    ),
                ),
            ),
            ({}, (None, False, False, ())),
        ],
        ids=["screen and control", "Mac", "Windows PC", "from Live", "nothing"],
    )
    async def test_should_pass_on_what_the_device_says_with_a_message(
        self,
        harness: _RpcHarness,
        offer: dict[str, object],
        passed_on: tuple[
            _Platform | None, bool, bool, tuple[live_context.SpokenTurn, ...]
        ],
    ) -> None:
        async with asyncio.timeout(5):
            device, _ = await _connect_client(harness, device_id="phone-a")
            await _request(
                device,
                "send",
                {
                    "conversation_id": "trip",
                    "client_message_id": "message-1",
                    "text": "Öffne die Karte 🗺",
                    **offer,
                },
            )
            [message] = harness.dispatcher.dispatched
            assert (
                message.screen_platform,
                message.can_control_android,
                message.from_live,
                message.call_context,
            ) == passed_on

    async def test_should_show_a_live_call_on_every_device(
        self, harness: _RpcHarness
    ) -> None:
        asked: list[dict[str, object]] = [
            {"speaker": "user", "text": "Olá! 🚆"},
            {"speaker": "voice", "text": "Hey. " * 1000},
            {"speaker": "user", "text": "Find a train", "is_request": True},
        ]
        thanks: dict[str, object] = {"speaker": "user", "text": "Thanks"}

        async with asyncio.timeout(5):
            device, _ = await _connect_client(harness, device_id="phone-a")
            other, _ = await _connect_client(harness, device_id="phone-b")
            send = {
                "conversation_id": "trip",
                "client_message_id": "message-1",
                "text": "Find a train",
                "spoken_lines": asked,
            }
            await _request(device, "send", send)
            await harness.chat_service.on_turn_started(
                "trip", client_message_id="message-1"
            )
            await device.send_message(
                message_codec.encode(
                    jsonrpcclient.request(
                        "add_spoken_lines",
                        params={"conversation_id": "trip", "lines": [thanks]},
                        id=2,
                    )
                )
            )
            seen = [await _recv_json(other)]
            while seen[-1]["method"] != "spoken_lines":
                seen.append(await _recv_json(other))

            [shown] = [item for item in seen if item["method"] == "message"]
            assert shown["params"]["content"] == "Find a train"
            assert shown["params"]["spoken_lines"] == asked
            assert seen[-1]["params"] == {
                "conversation_id": "trip",
                "message_id": shown["params"]["message_id"],
                "lines": [*asked, thanks],
            }

    async def test_should_save_a_call_without_a_request_once_and_keep_it_for_hermes(
        self, harness: _RpcHarness
    ) -> None:
        lines: list[dict[str, object]] = [
            {"speaker": "user", "text": "Who built the Eiffel Tower? 🗼"},
            {"speaker": "voice", "text": "Gustave Eiffel's company."},
        ]
        call = {
            "conversation_id": "tower",
            "lines": lines,
            "client_message_id": "call-1",
        }

        async with asyncio.timeout(5):
            device, _ = await _connect_client(harness, device_id="phone-a")
            shown = await _request(device, "add_spoken_lines", call)
            saved = await _recv_json(device)
            retried = await _request(device, "add_spoken_lines", call)

        assert (shown["method"], shown["params"]["role"]) == ("message", "user")
        assert (shown["params"]["content"], shown["params"]["spoken_lines"]) == (
            "",
            lines,
        )
        message_id = shown["params"]["message_id"]
        assert saved["result"] == retried["result"] == {"message_id": message_id}
        assert harness.dispatcher.dispatched == []
        assert harness.chat_service.take_untold_talk("tower") == (
            talk.SpokenLine(
                live_context.Speaker.USER, "Who built the Eiffel Tower? 🗼"
            ),
            talk.SpokenLine(live_context.Speaker.VOICE, "Gustave Eiffel's company."),
        )


class TestInboxReplies:
    async def test_should_only_allow_one_pending_reply_and_release_deleted_threads(
        self,
        harness: _RpcHarness,
    ) -> None:
        inbox = harness.inbox
        card = inbox.deliver(title=None, content="First")
        other = inbox.deliver(title=None, content="Second")
        async with inbox.reply_to(card.card_id, "thread"):
            with pytest.raises(inbox_domain.ReplyConflictError, match="already has"):
                async with inbox.reply_to(card.card_id, "second"):
                    pytest.fail("Duplicate reply was dispatched")
            with pytest.raises(
                inbox_domain.ReplyConflictError, match="already belongs"
            ):
                async with inbox.reply_to(other.card_id, "thread"):
                    pytest.fail("Two cards claimed the same thread")
        replied = dataclasses.replace(card, is_read=True, conversation_id="thread")
        assert [item for _, item in inbox.changes(after_revision=0, limit=2)] == [
            other,
            replied,
        ]
        await inbox.unlink_conversation("thread")
        assert [item for _, item in inbox.changes(after_revision=0, limit=2)] == [
            other,
            dataclasses.replace(card, is_read=True),
        ]


class TestConversationEmojiOverNoise:
    async def test_should_share_one_emoji_live_and_on_sync_after_rename(
        self, tmp_path: pathlib.Path
    ) -> None:
        excerpts: list[str] = []

        async def choose(text: str) -> str:
            excerpts.append(text)
            return "👩🏽‍💻"

        harness = _build_rpc_harness(tmp_path, choose_emoji=choose)
        harness.conversation_store.items["code"] = conversations.ConversationSummary(
            "code", "Code", 15, 200, "Hi", is_title_final=False
        )
        phone, _ = await _connect_client(harness, device_id="phone-a")
        tablet, _ = await _connect_client(harness, device_id="phone-b")
        service = harness.conversation_service
        try:
            service.suggest_emoji("code", "Hello!")
            service.suggest_emoji("code", "/help")
            service.suggest_emoji("code", "開" * 600)
            service.suggest_emoji("code", "different topic")
            async with asyncio.timeout(3):
                event = await _recv_json(phone)
                assert await _recv_json(tablet) == event
            assert event["method"] == "conversation"
            assert event["params"]["conversation_id"] == "code"
            assert event["params"]["emoji"] == "👩🏽‍💻"
            assert excerpts == ["開" * 500]
            await service.rename_conversation("code", "Editor")
            await _recv_json(tablet)
            sync = await _request(tablet, "sync", {"inbox_revision": 0})
            summary = sync["result"]["conversations"][0]
            assert summary["title"] == "Editor"
            assert summary["emoji"] == "👩🏽‍💻"
        finally:
            await _close(harness)


class TestConversationReadsOverNoise:
    async def test_should_share_advances_and_ignore_stale_reads_across_devices(
        self, harness: _RpcHarness
    ) -> None:
        harness.conversation_store.items["trip"] = conversations.ConversationSummary(
            "trip", "Trip", 15, 200, "Hi", is_title_final=False
        )
        phone, _ = await _connect_client(harness, device_id="phone-a")
        tablet, _ = await _connect_client(harness, device_id="phone-b")
        for source, other, through_id in (
            (phone, tablet, 9),
            (tablet, phone, 15),
        ):
            params = {"conversation_id": "trip", "through_id": through_id}
            event = await _request(source, "read_conversation", params)
            assert event == {
                "jsonrpc": "2.0",
                "method": "conversation_read",
                "params": params,
            }
            assert await _recv_json(other) == event
            assert (await _recv_json(source))["result"] == {}

        for through_id in (9, 15):
            result = await _request(
                phone,
                "read_conversation",
                {"conversation_id": "trip", "through_id": through_id},
            )
            assert result["result"] == {}
        sync = await _request(tablet, "sync", {"inbox_revision": 0})
        assert sync["result"]["conversations"] == [
            {
                "conversation_id": "trip",
                "title": "Trip",
                "latest_message_id": 15,
                "latest_message_preview": "Hi",
                "last_read_message_id": 15,
                "updated_at_ms": 200,
            }
        ]

    async def test_should_reject_unknown_chats_and_invalid_or_future_read_positions(
        self, harness: _RpcHarness
    ) -> None:
        harness.conversation_store.items.update(
            {
                "trip": conversations.ConversationSummary(
                    "trip", None, 7, 200, "Hi", is_title_final=False
                ),
            }
        )
        device, _ = await _connect_client(harness, device_id="phone-a")
        invalid = -32602
        for name, position, code in (
            ("missing", 1, -32005),
            ("bad/id", 1, invalid),
            ("trip", 0, invalid),
            ("trip", True, invalid),
            ("trip", "5", invalid),
            ("trip", 8, invalid),
            ("trip", 2**63, invalid),
        ):
            reply = await _request(
                device,
                "read_conversation",
                {"conversation_id": name, "through_id": position},
            )
            assert reply["error"]["code"] == code
        sync = await _request(device, "sync", {"inbox_revision": 0})
        assert all(
            "last_read_message_id" not in item
            for item in sync["result"]["conversations"]
        )


class TestChatRpcOverNoise:
    async def test_should_restore_only_missed_activity_and_replace_text_on_promotion(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            tablet, _ = await _connect_client(harness, device_id="phone-a")
            phone, _ = await _connect_client(
                harness, device_id="phone-b", first_message=_NOT_HELLO
            )
            service = harness.chat_service
            assert (await _select_conversation(tablet, "trip"))["result"] == {}
            await service.on_turn_started("trip", client_message_id="one")
            started = await _recv_json(tablet)
            service.on_tool_start(
                "trip",
                activity.ToolStartInput(
                    "search", tool_call_id="call", arguments="Paris"
                ),
            )
            assert (await _recv_json(tablet))["params"]["status"] == "running"
            await _request(
                phone, "hello", {"protocol_version": rpc_domain.PROTOCOL_VERSION}
            )
            assert await _recv_json(phone) == started
            service.on_tool_finish(
                "trip",
                activity.ToolFinishInput(
                    "search",
                    duration_ms=0,
                    tool_call_id="call",
                    arguments="Paris",
                    result="café",
                ),
            )
            finished = await _recv_json(tablet)
            service.on_stream_delta("trip", "朝 " * 100)
            first = await _recv_json(tablet)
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
            assert await _recv_json(phone) == await _recv_json(tablet)
            assert (
                await _request(
                    phone,
                    "visibility",
                    {"conversation_id": "other", "previews": []},
                )
            )["result"] == {}
            service.on_interim_message("trip", "Finding trains")
            assert (await _recv_json(tablet))["params"]["reset"] is True
            thought = await _recv_json(tablet)
            await service.on_assistant_reply(
                "trip", "Done", reply_to_client_message_id="one"
            )
            reply = await _recv_json(phone)
            assert reply == await _recv_json(tablet)
            assert [
                step["step_id"] for step in reply["params"]["activity"]["steps"]
            ] == ["call", thought["params"]["step_id"]]
            await service.on_turn_completed("trip", chat_domain.TurnStatus.FINISHED)
            assert await _recv_json(phone) == await _recv_json(tablet)

    async def test_should_stream_two_chats_to_one_computer(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            computer, _ = await _connect_client(harness, device_id="phone-a")
            service = harness.chat_service
            both = {
                "conversation_id": "trip",
                "other_conversation_ids": ["train"],
                "previews": [],
            }
            assert (await _request(computer, "visibility", both))["result"] == {}

            for chat, text in (("trip", "Porto"), ("train", "8:15 🚆")):
                await service.on_turn_started(chat)
                assert (await _recv_json(computer))["method"] == "turn"
                service.on_stream_delta(chat, text)
                delta = await _recv_json(computer)
                assert delta["method"] == "delta"
                assert delta["params"]["conversation_id"] == chat
                assert delta["params"]["delta"] == text

    async def test_should_replay_queued_drafts_and_remove_only_cancelled_messages(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            harness.dispatcher.pending_kind = chat_domain.PendingKind.QUEUED
            device, _ = await _connect_client(harness, device_id="phone-a")
            ids = {"conversation_id": "travel", "client_message_id": "trains"}
            await device.send_message(
                jsonrpcclient.request_json(
                    "send", params={**ids, "text": "Direct only"}
                ).encode()
            )
            event = await _recv_json(device)
            assert event["method"] == "pending_message"
            assert event["params"] == {
                **ids,
                "text": "Direct only",
                "removed": False,
                "is_queued": True,
                "attachments": [],
            }
            assert (await _recv_json(device))["result"]["pending"] is True
            peer, _ = await _connect_client(harness, device_id="phone-b")
            assert await _recv_json(peer) == event
            cancel = jsonrpcclient.request_json("cancel_queued", params=ids).encode()
            await device.send_message(cancel)
            removed = await _recv_json(device)
            assert removed["params"]["removed"] is True
            assert await _recv_json(peer) == removed
            assert (await _recv_json(device))["result"] == {"cancelled": True}
            await device.send_message(cancel)
            assert (await _recv_json(device))["result"] == {"cancelled": False}

    async def test_should_disconnect_all_idle_sessions_only_for_the_revoked_device(
        self, tmp_path: pathlib.Path, harness: _RpcHarness
    ) -> None:
        first, _ = await _connect_client(
            harness, device_id="phone-a", session_id="first"
        )
        second, _ = await _connect_client(
            harness, device_id="phone-a", session_id="second"
        )
        peer, _ = await _connect_client(harness, device_id="phone-b")
        _device_store(tmp_path).revoke_device("phone-a")

        async with asyncio.timeout(2):
            assert await first.recv_message() is None
            assert await second.recv_message() is None
            reply = await _request(
                peer, "hello", {"protocol_version": rpc_domain.PROTOCOL_VERSION}
            )
            assert reply["result"] == {}

    async def test_should_block_messages_and_events_as_soon_as_pairing_is_removed(
        self, tmp_path: pathlib.Path, harness: _RpcHarness
    ) -> None:
        device, _ = await _connect_client(harness, device_id="phone-a")
        peer, _ = await _connect_client(harness, device_id="phone-b")
        request = jsonrpcclient.request_json(
            "send",
            params={
                "conversation_id": "thread",
                "client_message_id": "revoked",
                "text": "Do not dispatch",
            },
        )
        _device_store(tmp_path).revoke_device("phone-a")
        harness.inbox.deliver(title=None, content="Private")
        async with asyncio.timeout(2):
            await harness.inbox.publish_arrivals()
            await device.send_message(request.encode())
            assert await device.recv_message() is None
            assert harness.dispatcher.dispatched == []
            assert (await _recv_json(peer))["params"]["content"] == "Private"

    def test_should_not_call_a_device_revoked_while_credentials_are_unreadable(
        self, tmp_path: pathlib.Path, harness: _RpcHarness
    ) -> None:
        (tmp_path / "secrets.json").write_text("{", encoding="utf-8")

        with pytest.raises(relay_domain.SessionAdmissionUnavailableError):
            harness.handler.admit(
                relay_domain.DeviceConnectSignal(
                    "opening", harness.keypair.mailbox_id, "phone-a"
                )
            )

    async def test_should_refuse_a_handshake_when_revoked_while_waiting_for_the_device(
        self, tmp_path: pathlib.Path, harness: _RpcHarness
    ) -> None:
        device, plugin = memory_channel.channel_pair()
        signal = relay_domain.DeviceConnectSignal(
            "opening", harness.keypair.mailbox_id, "phone-a"
        )
        session = harness.handler.admit(signal)
        assert session is not None
        task = asyncio.create_task(session(plugin))
        cipher = initiator.cipher(_DEVICE_A_PSK, harness.keypair.public_key)
        try:
            async with asyncio.timeout(2):
                await plugin.receiving.wait()
                _device_store(tmp_path).revoke_device("phone-a")
                with pytest.raises(noise_domain.NoiseHandshakeFailedError):
                    await initiator.handshake(
                        device, cipher, initial_payload=device_client.HELLO
                    )
        finally:
            await device.close()
            await task

    async def test_should_only_dispatch_an_ordered_complete_upload_in_its_own_session(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            device, _ = await _connect_client(harness, device_id="phone-a")
            peer, _ = await _connect_client(harness, device_id="phone-b")
            unpaired, _ = await _connect_client(harness, device_id=None)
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

            refused = await _request(unpaired, "upload_chunk", chunk)
            assert refused["error"]["data"]["reason"] == "unauthorized"
            first = await _request(device, "upload_chunk", chunk)
            assert first["result"] == {"next_offset": 3}
            for invalid in (
                dict(chunk, offset=1),
                dict(chunk, offset=4),
                dict(chunk, offset=3, client_message_id="other"),
                dict(chunk, offset=3, data="ZA=="),
                dict(chunk, offset=attachments.MAX_BYTES - 1),
            ):
                bad = await _request(device, "upload_chunk", invalid)
                assert bad["error"]["data"]["reason"] == "invalid_params"
            incomplete = await _request(device, "send", params)
            assert incomplete["error"]["data"]["reason"] == "invalid_params"
            tail = dict(chunk, offset=3, data=b"d")
            last = await _request(device, "upload_chunk", tail)
            assert last["result"] == {"next_offset": 4}
            stolen = await _request(peer, "send", params)
            assert stolen["error"]["data"]["reason"] == "invalid_params"
            assert harness.dispatcher.dispatched == []
            event = await _request(device, "send", params)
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
            assert (await _recv_json(device))["result"]["deduplicated"] is False
            assert harness.dispatcher.dispatched[0].attachments == (
                attachments.Upload(
                    "photo.jpg", "image/jpeg", b"abcd", inline_image=True
                ),
            )
            part = await _request(
                device, "get_attachment", {"id": "1" * 32, "offset": 2}
            )
            assert part["result"] == {
                "data": b"cd",
                "file_sha256": hashlib.sha256(b"abcd").hexdigest(),
            }
            replay = await _request(device, "send", params)
            assert replay["error"]["data"]["reason"] == "invalid_params"

    async def test_should_continue_an_interrupted_upload_on_the_next_connection(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            device, task = await _connect_client(
                harness, device_id="phone-a", session_id="first"
            )
            first = await _request(device, "upload_chunk", _upload_chunk(0, b"abc"))
            assert first["result"] == {"next_offset": 3}
            await device.close()
            await task
            again, _ = await _connect_client(
                harness, device_id="phone-a", session_id="second"
            )
            peer, _ = await _connect_client(harness, device_id="phone-b")
            assert await _upload_offset(peer, "upload") == 0
            assert await _upload_offset(again, "other") == 0
            assert await _upload_offset(again, "upload") == 3
            await _request(again, "upload_chunk", _upload_chunk(3, b"d"))
            await _request(again, "send", _staged_send(b"abcd"))
            assert harness.dispatcher.dispatched[0].attachments == (
                attachments.Upload("photo.jpg", "image/jpeg", b"abcd"),
            )

    async def test_should_keep_an_upload_when_hermes_could_not_take_the_message(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            device, _ = await _connect_client(harness, device_id="phone-a")
            await _request(device, "upload_chunk", _upload_chunk(0, b"abc"))
            harness.dispatcher.error = chat_domain.GatewayUnavailableError()
            refused = await _request(device, "send", _staged_send(b"abc"))
            assert refused["error"]["data"]["reason"] == "gateway_unavailable"
            assert await _upload_offset(device, "upload") == 3
            harness.dispatcher.error = None
            await _request(device, "send", _staged_send(b"abc"))
            await _recv_json(device)
            assert await _upload_offset(device, "upload") == 0

    async def test_should_refuse_a_damaged_upload_and_ask_for_it_again(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            device, _ = await _connect_client(harness, device_id="phone-a")
            await _request(device, "upload_chunk", _upload_chunk(0, b"abX"))
            refused = await _request(device, "send", _staged_send(b"abc"))
            assert refused["error"]["data"]["reason"] == "gateway_unavailable"
            assert harness.dispatcher.dispatched == []
            assert await _upload_offset(device, "upload") == 0

    async def test_should_drop_an_unfinished_upload_when_the_device_is_revoked(
        self, harness: _RpcHarness
    ) -> None:
        async with asyncio.timeout(5):
            device, task = await _connect_client(
                harness, device_id="phone-a", session_id="first"
            )
            paired = harness.devices.get_device("phone-a")
            assert paired is not None
            await _request(device, "upload_chunk", _upload_chunk(0, b"abc"))
            harness.devices.revoke_device("phone-a")
            await task
            harness.devices.add_device(paired)
            again, _ = await _connect_client(
                harness, device_id="phone-a", session_id="second"
            )
            assert await _upload_offset(again, "upload") == 0

    async def test_should_share_files_only_with_paired_devices_until_deletion(
        self,
        harness: _RpcHarness,
    ) -> None:
        async with asyncio.timeout(5):
            device, _ = await _connect_client(harness, device_id="phone-a")
            peer, _ = await _connect_client(harness, device_id="phone-b")
            unpaired, _ = await _connect_client(harness, device_id=None)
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
            download = {"id": "1" * 32}
            harness.dispatcher.error = chat_domain.GatewayUnavailableError()
            assert (await _request(device, "send", params))["error"]["data"][
                "reason"
            ] == "gateway_unavailable"
            assert (await _request(device, "get_attachment", download))["error"][
                "data"
            ]["reason"] == "not_found"
            harness.dispatcher.error = None
            event = {
                "jsonrpc": "2.0",
                "method": "message",
                "params": {
                    "conversation_id": "thread",
                    "client_message_id": "upload",
                    "attachments": [metadata],
                    "content": "",
                    "role": "user",
                    "timestamp_ms": _FIXED_TIME_MS,
                    "message_id": 1,
                },
            }
            assert await _request(device, "send", params) == event
            assert await _recv_json(peer) == event
            assert (await _recv_json(device))["result"] == {
                "attachments": [metadata],
                "deduplicated": False,
            }
            harness.dedup_store.prune_older_than(_FIXED_TIME + dt.timedelta(days=8))
            assert (await _request(device, "send", params))["result"] == {
                "attachments": [metadata],
                "deduplicated": True,
            }
            assert [m.attachments for m in harness.dispatcher.dispatched] == [
                (attachments.Upload("東京.txt", "text/plain", b"abc"),)
            ]
            assert (await _request(peer, "get_attachment", download))["result"] == {
                "data": b"abc",
                "file_sha256": hashlib.sha256(b"abc").hexdigest(),
            }
            assert (await _request(unpaired, "get_attachment", download))["error"][
                "data"
            ]["reason"] == "unauthorized"
            harness.chat_service.clear_conversation_state("thread")
            assert (await _request(peer, "get_attachment", download))["error"]["data"][
                "reason"
            ] == "not_found"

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
    async def test_should_reject_unsafe_uploads_without_echoing_payload_or_dispatching(
        self, harness: _RpcHarness, invalid: dict[str, str | int]
    ) -> None:
        async with asyncio.timeout(5):
            device, _ = await _connect_client(harness, device_id="phone-a")
            upload = {
                "name": "private.txt",
                "mime_type": "text/plain",
                "size_bytes": 6,
                "inline_image": False,
                **invalid,
            }
            response = await _request(
                device,
                "send",
                {
                    "conversation_id": "thread",
                    "client_message_id": "upload",
                    "text": "caption",
                    "attachments": [upload],
                    "data": b"secret",
                },
            )
            assert response["error"]["data"]["reason"] == "invalid_params"
            assert "secret" not in str(response)
            assert "private.txt" not in str(response)
            assert harness.dispatcher.dispatched == []

    async def test_should_share_read_and_reply_state_and_retry_failed_dispatch(
        self,
        harness: _RpcHarness,
    ) -> None:
        async with asyncio.timeout(5):
            device, _ = await _connect_client(harness, device_id="phone-a")
            peer, _ = await _connect_client(harness, device_id="phone-b")

            async def _send(method: str, **params: object) -> None:
                await device.send_message(
                    jsonrpcclient.request_json(method, params=params, id=1).encode()
                )

            async def _expect_card(expected: dict[str, object]) -> None:
                for channel in (device, peer):
                    assert await _recv_json(channel) == {
                        "jsonrpc": "2.0",
                        "method": "inbox",
                        "params": expected,
                    }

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
            assert (await _recv_json(device))["result"] == {}
            params = {
                "conversation_id": "thread",
                "client_message_id": "reply",
                "text": "Explain",
                "inbox_card_id": card.card_id,
            }
            harness.dispatcher.error = chat_domain.GatewayUnavailableError()
            await _send("send", **params)
            assert (await _recv_json(device))["error"]["code"] == -32004
            harness.dispatcher.error = None
            await _send("send", **params)
            expected["conversation_id"] = "thread"
            await _expect_card(expected)
            for channel in (device, peer):
                assert (await _recv_json(channel))["params"]["content"] == "Explain"
            assert (await _recv_json(device))["result"] == {"deduplicated": False}
            await _send("send", **params)
            assert (await _recv_json(device))["result"] == {"deduplicated": True}
            await _send(
                "send",
                **{
                    **params,
                    "conversation_id": "another",
                    "client_message_id": "different",
                },
            )
            assert (await _recv_json(device))["error"]["code"] == -32006
            await _send("sync", inbox_revision=0)
            assert (await _recv_json(device))["result"]["inbox"] == [expected]
            assert [message.reply_to for message in harness.dispatcher.dispatched] == [
                dataclasses.replace(card, is_read=True)
            ]

    async def test_should_stop_active_conversation_over_noise_rpc(
        self,
        harness: _RpcHarness,
    ) -> None:
        ch_b, _ = await _connect_client(harness, device_id="phone-b")
        await harness.chat_service.on_turn_started(
            "conv-stream",
            client_message_id="msg-1",
        )
        turn_start = await _recv_json(ch_b)
        assert turn_start["params"]["status"] == "started"

        stop_reply = await _request(
            ch_b, contract.STOP.name, {"conversation_id": "conv-stream"}
        )
        assert stop_reply["result"] == {"stopped": True}
        assert harness.dispatcher.stopped == [
            (
                "conv-stream",
                chat_domain.AuthenticatedSender(
                    device_id="phone-b",
                    device_name="Phone B",
                ),
            ),
        ]

    @pytest.mark.parametrize(
        ("method", "message"),
        [("send", {"client_message_id": "msg-1", "text": "Hello"}), ("stop", {})],
    )
    async def test_should_refuse_the_inbox_as_a_chat_and_report_an_offline_gateway(
        self, harness: _RpcHarness, method: str, message: dict[str, str]
    ) -> None:
        device, _ = await _connect_client(harness, device_id="phone-a")

        refused = await _request(
            device, method, {"conversation_id": "inbox", **message}
        )
        harness.dispatcher.error = chat_domain.GatewayUnavailableError()
        offline = await _request(device, method, {"conversation_id": "trip", **message})

        assert refused["error"]["code"] == -32602
        assert refused["error"]["data"]["reason"] == "invalid_params"
        assert offline["error"]["code"] == -32004
        assert offline["error"]["data"]["reason"] == "gateway_unavailable"

    async def test_should_sync_rename_delete_and_broadcast_conversation_events(
        self,
        harness: _RpcHarness,
    ) -> None:
        harness.conversation_store.items["conv-1"] = conversations.ConversationSummary(
            conversation_id="conv-1",
            title="Initial Title",
            is_title_final=False,
            latest_message_id=10,
            latest_message_preview="Hi",
            updated_at_ms=1_700_000_005_000,
        )
        harness.conversation_store.items["conv-2"] = conversations.ConversationSummary(
            conversation_id="conv-2",
            title="Other Chat",
            is_title_final=True,
            latest_message_id=20,
            latest_message_preview="Ready for pickup",
            updated_at_ms=1_700_000_010_000,
        )
        ch_a, _ = await _connect_client(harness, device_id="phone-a")
        ch_b, _ = await _connect_client(harness, device_id="phone-b")
        sync_reply = await _request(ch_a, contract.SYNC.name, {"inbox_revision": 0})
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
                    "latest_message_id": 20,
                    "latest_message_preview": "Ready for pickup",
                    "updated_at_ms": 1_700_000_010_000,
                },
                {
                    "conversation_id": "conv-1",
                    "title": "Initial Title",
                    "latest_message_id": 10,
                    "latest_message_preview": "Hi",
                    "updated_at_ms": 1_700_000_005_000,
                },
            ],
            "prompts": [],
            "inbox": [],
        }

        a_frames = [
            await _request(
                ch_a,
                contract.RENAME.name,
                {"conversation_id": "conv-1", "title": "NAS Backups 🚀"},
            ),
            await _recv_json(ch_a),
        ]
        a_result = next(frame for frame in a_frames if "result" in frame)
        a_event = next(frame for frame in a_frames if "method" in frame)
        b_event = await _recv_json(ch_b)
        assert a_result["result"] == {"title": "NAS Backups 🚀"}
        assert a_event["method"] == rpc_domain.EVENT_CONVERSATION
        assert a_event["params"]["action"] == "updated"
        assert a_event["params"]["title"] == "NAS Backups 🚀"
        assert b_event == a_event

        await harness.conversation_service.read_conversation("conv-1", 10)
        await harness.conversation_service.read_conversation("conv-2", 19)
        for channel in (ch_a, ch_b):
            assert (await _recv_json(channel))["params"]["through_id"] == 10
            assert (await _recv_json(channel))["params"]["through_id"] == 19
        original = harness.conversation_store.items["conv-1"]
        del_frames = [
            await _request(ch_a, contract.DELETE.name, {"conversation_id": "conv-1"}),
            await _recv_json(ch_a),
        ]
        del_result = next(frame for frame in del_frames if "result" in frame)
        del_event = next(frame for frame in del_frames if "method" in frame)
        b_del_event = await _recv_json(ch_b)
        assert del_result["result"] == {}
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

    async def test_should_return_not_found_and_conflict_errors_on_rename(
        self,
        harness: _RpcHarness,
    ) -> None:
        harness.conversation_store.items["conv-1"] = conversations.ConversationSummary(
            conversation_id="conv-1",
            title="First",
            is_title_final=False,
            latest_message_id=1,
            latest_message_preview="Hi",
            updated_at_ms=1_700_000_000_000,
        )
        harness.conversation_store.items["conv-2"] = conversations.ConversationSummary(
            conversation_id="conv-2",
            title="Taken Title",
            is_title_final=True,
            latest_message_id=2,
            latest_message_preview="Hi",
            updated_at_ms=1_700_000_000_000,
        )
        ch_a, _ = await _connect_client(harness, device_id="phone-a")
        conflict_reply = await _request(
            ch_a,
            contract.RENAME.name,
            {"conversation_id": "conv-1", "title": "Taken Title"},
        )
        assert conflict_reply["error"]["code"] == -32006
        assert conflict_reply["error"]["data"]["reason"] == "conflict"

        missing_reply = await _request(
            ch_a,
            contract.RENAME.name,
            {"conversation_id": "conv-missing", "title": "Valid"},
        )
        assert missing_reply["error"]["code"] == -32005
        assert missing_reply["error"]["data"]["reason"] == "not_found"

    async def test_should_serve_search_matches_over_noise(
        self, harness: _RpcHarness
    ) -> None:
        harness.history_store.save(
            chat_domain.ChatMessageEvent(
                "lease",
                chat_domain.MessageRole.USER,
                "How much notice do I owe? 🇵🇹",
                1_700_000_001_000,
            )
        )
        device, _ = await _connect_client(harness, device_id="phone-a")
        reply = await _request(device, contract.SEARCH.name, {"query": "notic"})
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

    async def test_should_serve_history_pages_fingerprints_and_errors_over_noise(
        self,
        harness: _RpcHarness,
    ) -> None:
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
        ch_a, _ = await _connect_client(harness, device_id="phone-a")
        newest_reply = await _request(
            ch_a,
            contract.HISTORY.name,
            {"conversation_id": "conv-hist", "limit": 2},
        )
        assert newest_reply["result"] == {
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
        }

        unchanged_reply = await _request(
            ch_a,
            contract.HISTORY.name,
            {
                "conversation_id": "conv-hist",
                "limit": 2,
                "fingerprint": history.compute_page_fingerprint(messages[1:3]),
            },
        )
        assert unchanged_reply["result"] == {
            "messages": [],
            "has_more": True,
            "unchanged": True,
        }

        bad_reply = await _request(
            ch_a,
            contract.HISTORY.name,
            {
                "conversation_id": "conv-hist",
                "limit": 50,
                "after_id": 1,
                "before_id": 3,
            },
        )
        assert bad_reply["error"]["code"] == -32602

    async def test_should_broadcast_steps_catch_up_mid_turn_and_return_history_steps(
        self,
        harness: _RpcHarness,
    ) -> None:
        ch_a, _ = await _connect_client(harness, device_id="phone-a")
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
            "duration_ms": None,
            "text": None,
            "tool_name": "web_search",
            "arguments": '{"query": "pasta"}',
            "result": None,
            "error": None,
        }

        ch_b, _ = await _connect_client(harness, device_id="phone-b")
        catchup_turn = await _recv_json(ch_b)
        assert catchup_turn["method"] == rpc_domain.EVENT_TURN
        assert await _select_conversation(ch_b, "conv-act") == {
            "jsonrpc": "2.0",
            "method": rpc_domain.EVENT_ACTIVITY,
            "params": {"steps": [thought_evt["params"], tool_start_evt["params"]]},
        }
        assert await _recv_json(ch_b) == {
            "jsonrpc": "2.0",
            "method": rpc_domain.EVENT_DELTA,
            "params": {
                "conversation_id": "conv-act",
                "delta": "",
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
                arguments='{"query": "pasta"}',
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
        hist_reply = await _request(
            ch_a,
            contract.HISTORY.name,
            {"conversation_id": "conv-act", "limit": 50},
        )
        (reply,) = hist_reply["result"]["messages"]
        assert reply["message_id"] == delivered["params"]["message_id"]
        assert [step["kind"] for step in reply["steps"]] == ["thought", "tool"]
        assert reply["steps"][1:] == [
            {
                "step_id": "call-1",
                "kind": "tool",
                "status": "completed",
                "duration_ms": 1200,
                "text": None,
                "tool_name": "web_search",
                "arguments": '{"query": "pasta"}',
                "result": '{"results": ["Via Tessa"]}',
                "error": None,
            },
        ]
