from __future__ import annotations

import asyncio
import dataclasses
import datetime as dt
import enum
import json
import threading
import types
from typing import TYPE_CHECKING, Any

import jsonrpcclient
from tests.chat import messages, read_store, stubs
from tests.prompts import stubs as prompt_stubs

from apollo_plugin.chat import (
    conversations,
    event_broadcaster,
    hermes_platform_adapter,
    hermes_turn_hooks,
    sync_adapter,
)
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.credentials import crypto_adapter
from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.noise import noiseprotocol_adapter
from apollo_plugin.prompts import domain as prompts_domain
from apollo_plugin.prompts import hermes_adapter as prompts_hermes
from apollo_plugin.prompts import rpc_adapter as prompts_rpc_adapter
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import jsonrpc_adapter, session_handler

if TYPE_CHECKING:
    from collections.abc import Callable

_FIXED_TIME = dt.datetime(2026, 12, 12, 6, 30, tzinfo=dt.UTC)
_FIXED_TIME_MS = chat_domain.datetime_to_epoch_ms(_FIXED_TIME)
_PHONE_A_PSK = bytes([0x31] * 32)
_PHONE_B_PSK = bytes([0x42] * 32)
_PHONE_C_PSK = bytes([0x53] * 32)


class _FakePlatform(enum.StrEnum):
    APOLLO = "apollo"


class _FakeMessageType(enum.StrEnum):
    TEXT = "text"
    COMMAND = "command"


class _FakeOutcome(enum.StrEnum):
    SUCCESS = "success"
    CANCELLED = "cancelled"


@dataclasses.dataclass
class _FakeSendResult:
    success: bool
    message_id: str | None = None
    error: str | None = None


@dataclasses.dataclass
class _FakeExecApprovalPrompt:
    chat_id: str
    session_key: str
    text: str
    actions: list[tuple[str, str, str]]
    command: str
    description: str
    smart_denied: bool
    metadata: dict[str, Any] | None = None
    request_id: str | None = None


class _FakeBasePlatformAdapter:
    def __init__(self, config: object, platform: object) -> None:
        self.config = config
        self.platform = platform
        self._running = True
        self._message_handler: object | None = object()

    async def send_exec_approval(self, prompt: object) -> object:
        return await self._send_exec_approval_prompt(prompt)

    async def _send_exec_approval_prompt(self, prompt: object) -> object:
        del prompt
        return _FakeSendResult(success=False, error="Not supported")

    @classmethod
    def supports_exec_approval_buttons(cls) -> bool:
        return (
            cls._send_exec_approval_prompt
            is not _FakeBasePlatformAdapter._send_exec_approval_prompt
        )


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
        self._bundle = bundle

    def load(self) -> credentials_domain.SecretsBundle | None:
        return self._bundle

    def save(self, bundle: credentials_domain.SecretsBundle) -> None:
        self._bundle = bundle


class _InMemoryDedupStore:
    def try_record(
        self,
        client_message_id: str,
        conversation_id: str,
        created_at: dt.datetime,
    ) -> bool:
        del client_message_id, conversation_id, created_at
        return True

    def delete(self, client_message_id: str) -> None:
        del client_message_id

    def prune_older_than(self, cutoff: dt.datetime) -> int:
        del cutoff
        return 0


class _StubConversationStore:
    async def list_conversations(self) -> tuple[conversations.ConversationSummary, ...]:
        return (
            conversations.ConversationSummary(
                conversation_id="conv-1",
                title="Dinner on Saturday",
                title_source=conversations.TitleSource.LLM,
                latest_message_id=4,
                created_at_ms=_FIXED_TIME_MS,
                updated_at_ms=_FIXED_TIME_MS,
            ),
        )

    async def get_conversation(
        self,
        conversation_id: str,
        *,
        include_history: bool = True,
    ) -> conversations.ConversationSummary | None:
        del conversation_id, include_history
        return None

    async def rename_conversation(
        self,
        conversation_id: str,
        title: str,
    ) -> conversations.ConversationSummary:
        return conversations.ConversationSummary(
            conversation_id=conversation_id,
            title=title,
            title_source=conversations.TitleSource.USER,
            latest_message_id=None,
            created_at_ms=_FIXED_TIME_MS,
            updated_at_ms=_FIXED_TIME_MS,
        )

    async def delete_conversation(self, conversation_id: str) -> bool:
        del conversation_id
        return True


class _FakeGatewaySession:
    async def connect(self, relay_url_override: str | None = None) -> bool:
        del relay_url_override
        return True

    async def disconnect(self) -> None:
        return None


def _fake_translate(key: str, **kwargs: object) -> str:
    table = {
        "gateway.clarify.skip_hint": 'Reply "skip" to skip this question.',
        "gateway.clarify.cancelled": "↩️ Clarification cancelled.",
        "gateway.clarify.expired": "⌛ Question expired.",
        "gateway.clarify.answered": "✅ answered: {response}",
    }
    raw = table.get(key, key)
    return raw.format(**kwargs) if kwargs else raw


class _NoPairing:
    def active_challenge(self) -> None: ...


class _Harness:
    def __init__(self, *, observe_returns: bool = True) -> None:
        self.clarify_answers: list[tuple[str, str]] = []
        self.approval_decisions: list[tuple[str, str, str]] = []
        self.settle_observers: dict[str, Callable[[str], None]] = {}
        self.pending_clarifies: dict[str, object] = {}

        def _resolve_clarify(clarify_id: str, response: str) -> bool:
            self.clarify_answers.append((clarify_id, response))
            self.pending_clarifies.pop(clarify_id, None)
            return True

        def _resolve_approval_card(
            session_key: str,
            choice: str,
            request_id: str,
        ) -> int:
            self.approval_decisions.append((session_key, choice, request_id))
            self.settle_observers.pop(request_id, None)
            return 1

        def _observe_settle(
            session_key: str,
            request_id: str,
            observer: Callable[[str], None],
        ) -> bool:
            del session_key
            if not observe_returns:
                return False
            self.settle_observers[request_id] = observer
            return True

        self.bridge = prompts_hermes.HermesPromptBridge(
            symbols=dataclasses.replace(
                prompt_stubs.SYMBOLS,
                resolve_gateway_clarify=_resolve_clarify,
                get_pending_clarify=self.pending_clarifies.get,
                clarify_skipped_sentinel="\x00skipped",
                resolve_gateway_approval_card=_resolve_approval_card,
                observe_gateway_settle=_observe_settle,
                approval_timeout_seconds=lambda: 300,
                ea_default_reason_text=lambda: "dangerous command",
                translate=_fake_translate,
            ),
        )
        self.event_hub = event_broadcaster.SessionEventHub()
        self.event_publisher = event_broadcaster.RpcChatEventPublisher(self.event_hub)
        self.flush_scheduler = event_broadcaster.AsyncioDeltaFlushScheduler()
        self.prompt_service = prompts_domain.PromptService(
            dataclasses.replace(
                prompt_stubs.PROMPTS,
                clarify_resolver=self.bridge,
                approval_resolver=self.bridge,
                event_publisher=self.event_publisher,
                clock=lambda: _FIXED_TIME,
                id_factory=lambda: "gen-id",
            ),
        )
        chat_service_holder: list[chat_domain.ChatService] = []

        def _build_runtime(
            dispatcher: chat_domain.ChatTurnDispatcher,
        ) -> hermes_platform_adapter.PlatformAdapterRuntime:
            chat_svc = chat_domain.ChatService(
                dataclasses.replace(
                    stubs.CHAT,
                    dedup_store=_InMemoryDedupStore(),
                    dispatcher=dispatcher,
                    event_publisher=self.event_publisher,
                    messages=messages.MemoryMessages(),
                    clock=lambda: _FIXED_TIME,
                    flush_scheduler=self.flush_scheduler,
                    has_active_prompt=self.prompt_service.has_active_prompt,
                ),
            )
            chat_service_holder.append(chat_svc)
            return dataclasses.replace(
                stubs.RUNTIME,
                session=_FakeGatewaySession(),
                chat_service=chat_svc,
                turn_hook_bridge=hermes_turn_hooks.HermesTurnHookBridge(),
                prompt_service=self.prompt_service,
                prompt_bridge=self.bridge,
            )

        self.adapter: Any = hermes_platform_adapter.create_apollo_platform_adapter(
            types.SimpleNamespace(extra={}),
            _build_runtime,
            symbols=hermes_platform_adapter.HermesPlatformSymbols(
                base_adapter_cls=_FakeBasePlatformAdapter,
                send_result_cls=_FakeSendResult,
                platform_factory=_FakePlatform,
                message_event_cls=types.SimpleNamespace,
                text_message_type=_FakeMessageType.TEXT,
                command_message_type=_FakeMessageType.COMMAND,
                translate=str,
            ),
        )
        self.chat_service: chat_domain.ChatService = chat_service_holder[0]
        chat_svc = self.chat_service
        self.event_hub.set_catchup_events_factory(
            stream_snapshot=chat_svc.stream_snapshot,
            factory=lambda: self.event_publisher.build_catchup_events(
                chat_svc.snapshot_active_turns(),
                timestamp_ms=_FIXED_TIME_MS,
            ),
        )

        key_gen = crypto_adapter.X25519KeyPairGenerator()
        keypair = key_gen.generate()
        self.server_public_key = keypair.public_key
        self.mailbox_id = keypair.mailbox_id
        bundle = credentials_domain.SecretsBundle(
            keypair=keypair,
            devices=(
                credentials_domain.PairedDevice(
                    device_id="phone-a",
                    name="Phone A",
                    shared_secret=_PHONE_A_PSK,
                    preview_key=b"\xaa" * 32,
                    paired_at=_FIXED_TIME,
                ),
                credentials_domain.PairedDevice(
                    device_id="phone-b",
                    name="Phone B",
                    shared_secret=_PHONE_B_PSK,
                    preview_key=b"\xbb" * 32,
                    paired_at=_FIXED_TIME,
                ),
                credentials_domain.PairedDevice(
                    device_id="phone-c",
                    name="Phone C",
                    shared_secret=_PHONE_C_PSK,
                    preview_key=b"\xcc" * 32,
                    paired_at=_FIXED_TIME,
                ),
            ),
        )
        secrets_svc = credentials_domain.SecretsService(
            repository=_InMemorySecretsRepo(bundle),
            key_generator=key_gen,
            clock=lambda: _FIXED_TIME,
        )
        conv_svc = conversations.ConversationService(
            conversations.ConversationDependencies(
                store=_StubConversationStore(),
                reads=read_store.MemoryReadStore(),
                event_publisher=self.event_publisher,
                clock=lambda: _FIXED_TIME,
                scheduler=self.flush_scheduler,
            ),
        )
        index = sync_adapter.ConversationIndex("test")
        inbox: Any = types.SimpleNamespace(changes=lambda **_query: ())
        prompt_rpc = prompts_rpc_adapter.PromptRpcAdapter(
            prompt_service=self.prompt_service,
        )

        def _build_rpc_server(
            context: rpc_domain.RpcSessionContext,
        ) -> rpc_domain.RpcSessionServer:
            is_authed = context.authenticated_device is not None
            rpc_svc = rpc_domain.CoreRpcService(
                plugin_version="0.1.0",
                handlers=rpc_domain.RpcHandlers(
                    sync_handler=sync_adapter.SyncSession(
                        index=index,
                        service=conv_svc,
                        inbox=inbox,
                        prompts=self.prompt_service.list_active_prompts,
                    )
                    if is_authed
                    else None,
                    respond_handler=prompt_rpc if is_authed else None,
                ),
            )
            return jsonrpc_adapter.JsonRpcNoiseServer(
                rpc_svc,
                event_observer=self.event_hub if is_authed else None,
            )

        self.session_handler = session_handler.NoiseRpcSessionHandler(
            secrets_provider=secrets_svc,
            cipher_factory=noiseprotocol_adapter.NoiseProtocolCipherFactory(),
            rpc_server_factory=_build_rpc_server,
            pairing_challenge_provider=_NoPairing(),
            on_device_revoked=lambda _device_id: None,
        )

    async def connect_phone(
        self,
        device_id: str,
        psk: bytes,
    ) -> tuple[noise_domain.NoiseEncryptedChannel, asyncio.Task[None]]:
        client_wire, server_wire = _make_channel_pair()
        signal = relay_domain.AppConnectSignal(
            session_id=f"sess-{device_id}",
            mailbox_id=self.mailbox_id,
            device_id=device_id,
        )
        session = self.session_handler.admit(signal)
        assert session is not None
        server_task = asyncio.create_task(session(server_wire))
        cipher = noiseprotocol_adapter.NoiseProtocolCipherFactory().create(
            noise_domain.NoiseHandshakeConfig(
                role=noise_domain.NoiseRole.INITIATOR,
                psk=psk,
                remote_static_public_key=self.server_public_key,
            ),
        )
        client_channel, _ = await noise_domain.perform_initiator_handshake(
            client_wire,
            cipher,
        )
        hello_reply = await _rpc_call(
            client_channel,
            rpc_domain.METHOD_HELLO,
            {"protocol_version": rpc_domain.PROTOCOL_VERSION},
            request_id=1,
        )
        assert "result" in hello_reply
        return client_channel, server_task


async def _rpc_call(
    channel: noise_domain.NoiseEncryptedChannel,
    method: str,
    params: dict[str, object],
    *,
    request_id: int,
) -> dict[str, Any]:
    payload = jsonrpcclient.request_json(method, params=params, id=request_id)
    await channel.send_message(payload.encode("utf-8"))
    while True:
        raw = await asyncio.wait_for(channel.recv_message(), timeout=2.0)
        assert raw is not None
        decoded: dict[str, Any] = json.loads(raw.decode("utf-8"))
        if decoded.get("id") == request_id:
            return decoded


async def _recv_notification(
    channel: noise_domain.NoiseEncryptedChannel,
) -> dict[str, Any]:
    raw = await asyncio.wait_for(channel.recv_message(), timeout=2.0)
    assert raw is not None
    return json.loads(raw.decode("utf-8"))


class TestPlatformPromptHooksAndRpc:
    def test_should_reject_a_question_without_a_conversation_or_thread(self) -> None:
        harness = _Harness()
        try:
            result = asyncio.run(
                harness.adapter.send_clarify(
                    chat_id="",
                    question="Which day?",
                    choices=["Friday", "Sunday"],
                    clarify_id="day",
                    session_key="apollo:dm:missing",
                ),
            )
            assert result == _FakeSendResult(
                success=False, error="missing Apollo conversation_id"
            )
        finally:
            harness.flush_scheduler.close()

    def test_should_expose_exec_approval_button_support_and_delivery_limits(
        self,
    ) -> None:
        harness = _Harness()

        assert type(harness.adapter).supports_exec_approval_buttons() is True
        assert (
            getattr(harness.adapter, "_EA_CMD_BUDGET", None)
            == hermes_platform_adapter.APOLLO_MAX_MESSAGE_LENGTH
        )
        assert harness.adapter.reports_partial_delivery is False

    def test_should_broadcast_clarify_resolve_first_answer_and_close_others(
        self,
    ) -> None:
        async def _scenario() -> None:
            harness = _Harness()
            phone_a, task_a = await harness.connect_phone("phone-a", _PHONE_A_PSK)
            phone_b, task_b = await harness.connect_phone("phone-b", _PHONE_B_PSK)

            harness.pending_clarifies["cl-1"] = types.SimpleNamespace(
                multi_select=False,
            )
            send_res = await harness.adapter.send_clarify(
                chat_id="conv-1",
                question=(
                    'Which time should I book?\nReply "skip" to skip this question.'
                ),
                choices=["7:30 PM (Recommended)", "7:15 PM"],
                clarify_id="cl-1",
                session_key="apollo:dm:conv-1",
            )
            assert send_res.success is True
            assert send_res.message_id == "clarify:cl-1"

            event_a = await _recv_notification(phone_a)
            event_b = await _recv_notification(phone_b)
            expected_prompt_event = {
                "jsonrpc": "2.0",
                "method": "prompt",
                "params": {
                    "prompt_id": "clarify:cl-1",
                    "conversation_id": "conv-1",
                    "kind": "question",
                    "timestamp_ms": _FIXED_TIME_MS,
                    "question": {
                        "question": "Which time should I book?",
                        "choices": [
                            {"label": "7:30 PM", "recommended": True},
                            {"label": "7:15 PM", "recommended": False},
                        ],
                        "multi_select": False,
                        "allow_free_text": True,
                        "allow_skip": True,
                    },
                    "approval": None,
                    "model_picker": None,
                    "choice_picker": None,
                    "slash_confirm": None,
                },
            }
            assert event_a == expected_prompt_event
            assert event_b == expected_prompt_event

            phone_c, task_c = await harness.connect_phone("phone-c", _PHONE_C_PSK)

            sync_reply = await _rpc_call(
                phone_c,
                rpc_domain.METHOD_SYNC,
                {"inbox_revision": 0},
                request_id=2,
            )
            assert sync_reply["result"]["prompts"] == [expected_prompt_event["params"]]
            known: dict[str, object] = {
                "inbox_revision": 0,
                "known_prompt_ids": ["clarify:cl-1"],
            }
            same = await _rpc_call(phone_c, rpc_domain.METHOD_SYNC, known, request_id=3)
            assert same["result"]["prompts"] == []
            assert same["result"]["closed_prompt_ids"] == []

            respond_a = await _rpc_call(
                phone_a,
                rpc_domain.METHOD_RESPOND,
                {
                    "prompt_id": "clarify:cl-1",
                    "conversation_id": "conv-1",
                    "choice": "7:30 PM",
                },
                request_id=3,
            )
            assert respond_a == {
                "jsonrpc": "2.0",
                "id": 3,
                "result": {
                    "prompt_id": "clarify:cl-1",
                    "conversation_id": "conv-1",
                    "accepted": True,
                    "reason": "answered",
                },
            }
            assert harness.clarify_answers == [("cl-1", "7:30 PM")]

            expected_closed = {
                "jsonrpc": "2.0",
                "method": "prompt_closed",
                "params": {
                    "prompt_id": "clarify:cl-1",
                    "conversation_id": "conv-1",
                    "kind": "question",
                    "reason": "answered",
                    "timestamp_ms": _FIXED_TIME_MS,
                },
            }
            assert await _recv_notification(phone_b) == expected_closed
            assert await _recv_notification(phone_c) == expected_closed
            closed = await _rpc_call(
                phone_c, rpc_domain.METHOD_SYNC, known, request_id=4
            )
            assert closed["result"]["closed_prompt_ids"] == ["clarify:cl-1"]

            late_b = await _rpc_call(
                phone_b,
                rpc_domain.METHOD_RESPOND,
                {
                    "prompt_id": "clarify:cl-1",
                    "conversation_id": "conv-1",
                    "choice": "7:15 PM",
                },
                request_id=4,
            )
            assert late_b["error"]["code"] == jsonrpc_adapter.ERROR_CODE_NOT_FOUND

            for ch in (phone_a, phone_b, phone_c):
                await ch.close()
            await asyncio.gather(task_a, task_b, task_c)
            harness.flush_scheduler.close()

        asyncio.run(_scenario())

    def test_should_close_approval_prompt_when_worker_thread_settle_fires_timeout(
        self,
    ) -> None:
        async def _scenario() -> None:
            harness = _Harness()
            phone_a, task_a = await harness.connect_phone("phone-a", _PHONE_A_PSK)

            prompt = _FakeExecApprovalPrompt(
                chat_id="conv-1",
                session_key="apollo:dm:conv-1",
                text="rendered",
                actions=[
                    ("Allow Once", "once", "primary"),
                    ("Deny", "deny", "danger"),
                ],
                command="rm -rf /volume1/backups/old",
                description="dangerous command",
                smart_denied=True,
                request_id="req-timeout",
            )
            res = await harness.adapter.send_exec_approval(prompt)
            assert res.success is True

            opened = await _recv_notification(phone_a)
            assert opened["method"] == "prompt"
            assert opened["params"]["approval"] == {
                "command": "rm -rf /volume1/backups/old",
                "reason": None,
                "actions": [
                    {"label": "Allow Once", "choice": "once", "style": "primary"},
                    {"label": "Deny", "choice": "deny", "style": "danger"},
                ],
                "smart_denied": True,
                "timeout_seconds": 300,
            }

            observer = harness.settle_observers["req-timeout"]
            worker = threading.Thread(target=observer, args=("timeout",))
            worker.start()
            worker.join(timeout=2.0)

            closed = await _recv_notification(phone_a)
            assert closed == {
                "jsonrpc": "2.0",
                "method": "prompt_closed",
                "params": {
                    "prompt_id": "approval:req-timeout",
                    "conversation_id": "conv-1",
                    "kind": "approval",
                    "reason": "timed_out",
                    "timestamp_ms": _FIXED_TIME_MS,
                },
            }

            await phone_a.close()
            await task_a
            harness.flush_scheduler.close()

        asyncio.run(_scenario())

    def test_should_suppress_mid_turn_progress_send_while_prompt_is_active(
        self,
    ) -> None:
        async def _scenario() -> None:
            harness = _Harness()
            assert harness.chat_service is not None
            phone_a, task_a = await harness.connect_phone("phone-a", _PHONE_A_PSK)

            await harness.chat_service.on_turn_started(
                "conv-1",
                client_message_id="msg-1",
            )
            turn_evt = await _recv_notification(phone_a)
            assert turn_evt["method"] == "turn"

            await harness.adapter.send_clarify(
                chat_id="conv-1",
                question="Proceed?",
                choices=["Yes", "No"],
                clarify_id="cl-prog",
                session_key="apollo:dm:conv-1",
            )
            prompt_evt = await _recv_notification(phone_a)
            assert prompt_evt["method"] == "prompt"

            progress_res = await harness.adapter.send(
                chat_id="conv-1",
                content="💻 Running...",
                reply_to=None,
                metadata=None,
            )
            assert progress_res.success is True
            assert str(progress_res.message_id).startswith("progress-")

            await harness.adapter.retire_clarify_card(
                "cl-prog",
                "↩️ Clarification cancelled.",
            )
            closed_evt = await _recv_notification(phone_a)
            assert closed_evt["method"] == "prompt_closed"
            assert closed_evt["params"]["reason"] == "cancelled"

            await phone_a.close()
            await task_a
            harness.flush_scheduler.close()

        asyncio.run(_scenario())

    def test_should_reject_respond_rpc_on_unauthenticated_service(self) -> None:
        async def _scenario() -> None:
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            dummy_channel: Any = object()
            session = jsonrpc_adapter.JsonRpcNoiseSession(
                dummy_channel,
                service,
            )
            req = jsonrpcclient.request_json(
                rpc_domain.METHOD_RESPOND,
                params={
                    "prompt_id": "clarify:1",
                    "conversation_id": "conv-1",
                    "skip": True,
                },
                id=9,
            )
            raw_reply = await session.handle_raw_message(req.encode("utf-8"))
            assert raw_reply is not None
            reply = json.loads(raw_reply.decode("utf-8"))
            assert reply["error"]["code"] == jsonrpc_adapter.ERROR_CODE_UNAUTHORIZED
            assert reply["error"]["data"]["reason"] == "unauthorized"

        asyncio.run(_scenario())
