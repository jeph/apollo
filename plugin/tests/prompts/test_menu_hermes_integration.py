from __future__ import annotations

import asyncio
import datetime as dt
import types
from typing import TYPE_CHECKING, Any

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import event_broadcaster, hermes_platform_adapter
from apollo_plugin.prompts import domain as prompts_domain
from apollo_plugin.prompts import hermes_adapter as prompts_hermes
from apollo_plugin.prompts import rpc_adapter as prompts_rpc
from apollo_plugin.rpc import domain as rpc_domain

if TYPE_CHECKING:
    from collections.abc import Mapping


class _FakeBaseAdapter:
    def __init__(self, platform_config: object, platform: object) -> None:
        self.config = platform_config
        self.platform = platform
        self._running = False
        self._message_handler: object | None = None

    def build_source(self, **kwargs: object) -> object:
        return types.SimpleNamespace(**kwargs)

    async def handle_message(self, event: object) -> None:
        del event


class _FakeSendResult:
    def __init__(
        self,
        *,
        success: bool,
        message_id: str | None = None,
        error: str | None = None,
    ) -> None:
        self.success = success
        self.message_id = message_id
        self.error = error


class _FakeGatewaySession:
    async def connect(self, relay_url_override: str | None = None) -> bool:
        del relay_url_override
        return True

    async def disconnect(self) -> None:
        return


class _FakeDedupStore:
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

    def close(self) -> None:
        return


class _FakeTranscriptReader:
    async def latest_message_id(self, conversation_id: str) -> int:
        del conversation_id
        return 0

    async def find_recent_messages(
        self,
        conversation_id: str,
        *,
        after_id: int = 0,
    ) -> tuple[chat_domain.PersistedMessage, ...]:
        del conversation_id, after_id
        return ()


class _RecordingEventSender:
    def __init__(self) -> None:
        self.events: list[tuple[str, dict[str, object]]] = []

    async def send_event(
        self,
        method: str,
        params: Mapping[str, object],
    ) -> None:
        self.events.append((method, dict(params)))


_TRANSLATIONS: dict[str, str] = {
    "gateway.usage_limit.picker_title": "Keep going on another model:",
    "platform.discord.slash_confirm.approve_once": "Approve Once",
    "platform.discord.slash_confirm.always_approve": "Always Approve",
    "platform.discord.slash_confirm.cancel": "Cancel",
    "platform.discord.picker.switch_anyway": "Switch anyway",
}


def _fake_translate(key: str, **kwargs: object) -> str:
    template = _TRANSLATIONS.get(key, key)
    return template.format(**kwargs) if kwargs else template


class TestHermesPromptBridgeMenus:
    def test_should_bridge_slash_confirm_and_model_guard_helpers(self) -> None:
        async def _scenario() -> None:
            pending_store: dict[str, dict[str, object]] = {
                "apollo:dm:conv-1": {"confirm_id": "42"},
            }

            async def _resolve(
                session_key: str,
                confirm_id: str,
                choice: str,
            ) -> str | None:
                entry = pending_store.get(session_key)
                if entry is None or entry.get("confirm_id") != confirm_id:
                    return None
                pending_store.pop(session_key, None)
                return f"ran:{choice}"

            def _clear(session_key: str, *, confirm_id: str | None = None) -> bool:
                entry = pending_store.get(session_key)
                if entry is None:
                    return False
                if confirm_id is not None and entry.get("confirm_id") != confirm_id:
                    return False
                pending_store.pop(session_key, None)
                return True

            def _clear_if_stale(_session_key: str, timeout: float = 300) -> bool:
                del timeout
                return False

            bridge = prompts_hermes.HermesPromptBridge(
                symbols=prompts_hermes.HermesPromptSymbols(
                    resolve_gateway_clarify=lambda _cid, _resp: True,
                    get_pending_clarify=lambda _cid: None,
                    clarify_skipped_sentinel="skip",
                    resolve_gateway_approval=lambda _sk, _choice: 1,
                    resolve_gateway_approval_card=lambda _sk, _choice, _rid: 1,
                    observe_gateway_settle=lambda _sk, _rid, _cb: True,
                    approval_timeout_seconds=lambda: 300,
                    ea_default_reason_text=lambda: "dangerous command",
                    translate=_fake_translate,
                    resolve_slash_confirm=_resolve,
                    get_pending_slash_confirm=pending_store.get,
                    clear_slash_confirm=_clear,
                    clear_if_stale_slash_confirm=_clear_if_stale,
                    slash_confirm_default_timeout=300,
                    combined_selection_warning=lambda model, provider="": (
                        types.SimpleNamespace(
                            kind="cost",
                            title="Expensive Model Warning",
                            model=model,
                            provider=provider,
                            message="Costs more",
                        )
                        if model == "opus"
                        else None
                    ),
                    get_provider_label=lambda slug: (
                        "Anthropic" if slug == "anthropic" else slug
                    ),
                    picker_row_suffix=lambda row, model_id: (
                        "3\u00d7"
                        if isinstance(row, dict) and model_id == "opus"
                        else ""
                    ),
                ),
            )

            assert bridge.slash_confirm_timeout_seconds() == 300
            assert bridge.slash_confirm_action_labels() == (
                "Approve Once",
                "Always Approve",
                "Cancel",
            )
            assert bridge.model_warning_confirm_label() == "Switch anyway"
            assert bridge.provider_display_name("anthropic") == "Anthropic"
            assert bridge.model_usage_badge({"slug": "anthropic"}, "opus") == "3\u00d7"
            assert bridge.model_usage_badge({"slug": "anthropic"}, "sonnet") is None
            assert (
                bridge.is_usage_limit_offer_title("Keep going on another model:")
                is True
            )
            assert (
                bridge.is_usage_limit_offer_title("🧠 **Reasoning Settings**") is False
            )

            warning = await bridge.check_model_selection("opus", provider="anthropic")
            assert warning == prompts_domain.ModelSelectionWarning(
                kind="cost",
                title="Expensive Model Warning",
                model="opus",
                provider="anthropic",
                message="Costs more",
            )
            assert (
                await bridge.check_model_selection("sonnet", provider="anthropic")
                is None
            )

            assert bridge.is_slash_confirm_pending("apollo:dm:conv-1", "42") is True
            resolved = await bridge.resolve_slash_confirm(
                "apollo:dm:conv-1",
                "42",
                prompts_domain.SlashConfirmDecision.ONCE,
            )
            assert resolved == prompts_domain.SlashConfirmResolution(
                resolved=True,
                reply_text="ran:once",
            )
            assert bridge.is_slash_confirm_pending("apollo:dm:conv-1", "42") is False

        asyncio.run(_scenario())


async def _build_menu_harness() -> tuple[
    Any,
    prompts_domain.PromptService,
    prompts_rpc.PromptRpcAdapter,
    _RecordingEventSender,
    event_broadcaster.AsyncioDeltaFlushScheduler,
]:
    hub = event_broadcaster.SessionEventHub()
    publisher = event_broadcaster.RpcChatEventPublisher(hub)
    scheduler = event_broadcaster.AsyncioDeltaFlushScheduler()
    sender = _RecordingEventSender()
    await hub.register(sender)

    pending_slash: dict[str, dict[str, object]] = {
        "apollo:dm:conv-1": {"confirm_id": "99"},
    }

    async def _resolve_slash(
        session_key: str,
        confirm_id: str,
        choice: str,
    ) -> str | None:
        entry = pending_slash.get(session_key)
        if entry is None or entry.get("confirm_id") != confirm_id:
            return None
        pending_slash.pop(session_key, None)
        return f"Reloaded MCP ({choice})"

    def _clear_slash(
        session_key: str,
        *,
        confirm_id: str | None = None,
    ) -> bool:
        del confirm_id
        return pending_slash.pop(session_key, None) is not None

    def _clear_if_stale_noop(_session_key: str, timeout: float = 300) -> bool:
        del timeout
        return False

    def _no_warning(_model: str, provider: str = "") -> object | None:
        del provider
        return None

    prompt_bridge = prompts_hermes.HermesPromptBridge(
        symbols=prompts_hermes.HermesPromptSymbols(
            resolve_gateway_clarify=lambda _cid, _resp: True,
            get_pending_clarify=lambda _cid: None,
            clarify_skipped_sentinel="skip",
            resolve_gateway_approval=lambda _sk, _choice: 1,
            resolve_gateway_approval_card=lambda _sk, _choice, _rid: 1,
            observe_gateway_settle=lambda _sk, _rid, _cb: True,
            approval_timeout_seconds=lambda: 300,
            ea_default_reason_text=lambda: "dangerous command",
            translate=_fake_translate,
            resolve_slash_confirm=_resolve_slash,
            get_pending_slash_confirm=pending_slash.get,
            clear_slash_confirm=_clear_slash,
            clear_if_stale_slash_confirm=_clear_if_stale_noop,
            slash_confirm_default_timeout=300,
            combined_selection_warning=_no_warning,
            get_provider_label=lambda slug: (
                "Custom endpoint" if slug == "custom" else slug
            ),
            picker_row_suffix=lambda _row, _model_id: "",
        ),
    )

    chat_service_box: list[chat_domain.ChatService] = []
    counter = 0

    def _next_id() -> str:
        nonlocal counter
        counter += 1
        return f"m-{counter}"

    class _DeferredReplyPublisher:
        async def publish_reply(self, conversation_id: str, content: str) -> None:
            await chat_service_box[0].on_assistant_reply(conversation_id, content)

    prompt_service = prompts_domain.PromptService(
        prompts_domain.PromptDependencies(
            clarify_resolver=prompt_bridge,
            approval_resolver=prompt_bridge,
            slash_confirm_resolver=prompt_bridge,
            model_selection_guard=prompt_bridge,
            reply_publisher=_DeferredReplyPublisher(),
            timer_scheduler=scheduler,
            event_publisher=publisher,
            clock=lambda: dt.datetime(2026, 12, 12, 12, 0, tzinfo=dt.UTC),
            id_factory=_next_id,
        ),
    )
    prompt_rpc_adapter = prompts_rpc.PromptRpcAdapter(
        prompt_service=prompt_service,
    )

    def _runtime_factory(
        dispatcher: chat_domain.ChatTurnDispatcher,
    ) -> hermes_platform_adapter.PlatformAdapterRuntime:
        chat_service = chat_domain.ChatService(
            chat_domain.ChatDependencies(
                dedup_store=_FakeDedupStore(),
                dispatcher=dispatcher,
                event_publisher=publisher,
                transcript_reader=_FakeTranscriptReader(),
                clock=lambda: dt.datetime(2026, 12, 12, 12, 0, tzinfo=dt.UTC),
                flush_scheduler=scheduler,
                has_active_prompt=prompt_service.has_active_prompt,
            ),
        )
        chat_service_box.append(chat_service)
        return hermes_platform_adapter.PlatformAdapterRuntime(
            session=_FakeGatewaySession(),
            chat_service=chat_service,
            stop_anchor_id_factory=lambda: "stop-1",
            prompt_service=prompt_service,
            prompt_bridge=prompt_bridge,
        )

    adapter: Any = hermes_platform_adapter.create_apollo_platform_adapter(
        types.SimpleNamespace(extra={}),
        _runtime_factory,
        symbols=hermes_platform_adapter.HermesPlatformSymbols(
            base_adapter_cls=_FakeBaseAdapter,
            send_result_cls=_FakeSendResult,
            platform_factory=lambda name: name,
            message_event_cls=types.SimpleNamespace,
            text_message_type="text",
            command_message_type="command",
            translate=str,
        ),
    )
    return adapter, prompt_service, prompt_rpc_adapter, sender, scheduler


class TestPlatformAdapterMenuHooksIntegration:
    def test_should_bridge_model_choice_and_slash_confirm_over_events_and_rpc(
        self,
    ) -> None:
        async def _scenario() -> None:
            (
                adapter,
                prompt_service,
                prompt_rpc_adapter,
                sender,
                scheduler,
            ) = await _build_menu_harness()

            async def _on_model_selected(
                _chat_id: str,
                model_id: str,
                provider_slug: str,
            ) -> str:
                return f"Model switched to {model_id} ({provider_slug})"

            model_send = await adapter.send_model_picker(
                chat_id="conv-1",
                providers=[
                    {
                        "slug": "custom",
                        "name": "Custom endpoint",
                        "is_current": True,
                        "models": ["fake-gpt", "fake-gpt-pro"],
                        "total_models": 2,
                    },
                ],
                current_model="fake-gpt",
                current_provider="custom",
                session_key="apollo:dm:conv-1",
                on_model_selected=_on_model_selected,
            )
            assert model_send.success is True
            assert model_send.message_id == "model_picker:m-1"

            event_obj = types.SimpleNamespace(
                source=types.SimpleNamespace(chat_id="conv-1"),
                message_id="cmd-1",
            )
            await adapter.on_processing_complete(event_obj, "success")
            assert len(prompt_service.list_active_prompts()) == 1

            assert sender.events[0] == (
                rpc_domain.EVENT_PROMPT,
                {
                    "prompt_id": "model_picker:m-1",
                    "conversation_id": "conv-1",
                    "kind": "model_picker",
                    "timestamp_ms": 1797076800000,
                    "question": None,
                    "approval": None,
                    "model_picker": {
                        "current_model": "fake-gpt",
                        "current_provider": "custom",
                        "current_provider_name": "Custom endpoint",
                        "providers": [
                            {
                                "slug": "custom",
                                "name": "Custom endpoint",
                                "is_current": True,
                                "total_models": 2,
                                "plan_line": None,
                                "models": [
                                    {
                                        "model_id": "fake-gpt",
                                        "label": "fake-gpt",
                                        "is_current": True,
                                        "usage_badge": None,
                                    },
                                    {
                                        "model_id": "fake-gpt-pro",
                                        "label": "fake-gpt-pro",
                                        "is_current": False,
                                        "usage_badge": None,
                                    },
                                ],
                            },
                        ],
                        "timeout_seconds": 120,
                    },
                    "choice_picker": None,
                    "slash_confirm": None,
                },
            )

            model_resp = await prompt_rpc_adapter.handle_respond(
                rpc_domain.RespondRequest(
                    prompt_id="model_picker:m-1",
                    conversation_id="conv-1",
                    provider="custom",
                    choice="fake-gpt-pro",
                ),
            )
            assert model_resp.reason is rpc_domain.PromptCloseReason.ANSWERED

            slash_send = await adapter.send_slash_confirm(
                chat_id="conv-1",
                title="/reload mcp",
                message="Reload MCP?\n\n_Text fallback: reply `/approve`._",
                session_key="apollo:dm:conv-1",
                confirm_id="99",
            )
            assert slash_send.success is True
            await adapter.on_processing_complete(event_obj, "success")
            assert [p.prompt_id for p in prompt_service.list_active_prompts()] == [
                "slash_confirm:99",
            ]

            slash_resp = await prompt_rpc_adapter.handle_respond(
                rpc_domain.RespondRequest(
                    prompt_id="slash_confirm:99",
                    conversation_id="conv-1",
                    choice="once",
                ),
            )
            assert slash_resp.reason is rpc_domain.PromptCloseReason.ANSWERED

            assistant_messages = [
                params["content"]
                for method, params in sender.events
                if method == rpc_domain.EVENT_MESSAGE
                and params.get("role") == "assistant"
            ]
            assert assistant_messages == [
                "Model switched to fake-gpt-pro (custom)",
                "Reloaded MCP (once)",
            ]

            scheduler.close()
            prompt_service.close()

        asyncio.run(_scenario())

    def test_should_bridge_choice_picker_and_mark_usage_limit_offer(self) -> None:
        async def _scenario() -> None:
            (
                adapter,
                prompt_service,
                prompt_rpc_adapter,
                sender,
                scheduler,
            ) = await _build_menu_harness()
            picked: list[tuple[str, str]] = []

            async def _on_choice(chat_id: str, value: str) -> str:
                picked.append((chat_id, value))
                return f"Switched to {value}"

            send_res = await adapter.send_choice_picker(
                chat_id="conv-1",
                title="Keep going on another model:",
                choices=[
                    {
                        "value": "claude-haiku-4.5",
                        "label": "Switch to claude-haiku-4.5 (cheaper)",
                        "is_current": False,
                    },
                ],
                session_key="apollo:dm:conv-1",
                on_choice_selected=_on_choice,
            )
            assert send_res.success is True
            assert sender.events[0][0] == rpc_domain.EVENT_PROMPT
            choice_payload = sender.events[0][1]["choice_picker"]
            assert choice_payload == {
                "title": "Keep going on another model:",
                "subtitle": None,
                "choices": [
                    {
                        "value": "claude-haiku-4.5",
                        "label": "Switch to claude-haiku-4.5 (cheaper)",
                        "is_current": False,
                    },
                ],
                "allow_cancel": True,
                "is_offer": True,
                "timeout_seconds": 120,
            }

            resp = await prompt_rpc_adapter.handle_respond(
                rpc_domain.RespondRequest(
                    prompt_id="choice_picker:m-1",
                    conversation_id="conv-1",
                    choice="claude-haiku-4.5",
                ),
            )
            assert resp.reason is rpc_domain.PromptCloseReason.ANSWERED
            assert picked == [("conv-1", "claude-haiku-4.5")]

            scheduler.close()
            prompt_service.close()

        asyncio.run(_scenario())
