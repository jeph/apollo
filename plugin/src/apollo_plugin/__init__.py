from __future__ import annotations

import asyncio
import dataclasses
import datetime as dt
import os
import secrets
import uuid
from typing import TYPE_CHECKING, Any

import sqlalchemy.exc

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import (
    attachment_store,
    conversations,
    event_broadcaster,
    hermes_conversation_store,
    hermes_emoji,
    hermes_media,
    hermes_persistence,
    hermes_platform_adapter,
    hermes_turn_hooks,
    history,
    message_store,
    rpc_adapter,
    search,
    search_index,
    sqlalchemy_store,
    sync_adapter,
)
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.commands import domain as commands_domain
from apollo_plugin.commands import hermes_adapter as commands_hermes
from apollo_plugin.commands import rpc_adapter as commands_rpc_adapter
from apollo_plugin.credentials import crypto_adapter, file_store
from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.inbox import bridge as inbox_bridge
from apollo_plugin.inbox import domain as inbox_domain
from apollo_plugin.inbox import hermes_adapter as inbox_hermes
from apollo_plugin.inbox import rpc_adapter as inbox_rpc
from apollo_plugin.inbox import sqlalchemy_store as inbox_storage
from apollo_plugin.lifecycle import domain as lifecycle_domain
from apollo_plugin.lifecycle import hermes_adapter, hermes_api
from apollo_plugin.live import calls as live_calls
from apollo_plugin.live import domain as live_domain
from apollo_plugin.live import rpc_adapter as live_rpc
from apollo_plugin.noise import noiseprotocol_adapter
from apollo_plugin.pairing import domain as pairing_domain
from apollo_plugin.pairing import file_store as pairing_file_store
from apollo_plugin.pairing import qr_adapter
from apollo_plugin.phone import rpc_adapter as phone_rpc
from apollo_plugin.phone import service as phone_service
from apollo_plugin.prompts import domain as prompts_domain
from apollo_plugin.prompts import hermes_adapter as prompts_hermes
from apollo_plugin.prompts import rpc_adapter as prompts_rpc_adapter
from apollo_plugin.push import domain as push_domain
from apollo_plugin.push import preview, registration
from apollo_plugin.push import rpc_adapter as push_rpc
from apollo_plugin.push import service as push_service
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.relay import status_store, ws_adapter
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import jsonrpc_adapter, session_handler, upload_buffer
from apollo_plugin.screen import domain as screen_domain
from apollo_plugin.screen import rpc_adapter as screen_rpc
from apollo_plugin.shared import session_requests
from apollo_plugin.status import domain as status_domain
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Mapping

    from apollo_plugin.chat import attachments as media


PLUGIN_METADATA = lifecycle_domain.PluginMetadata(
    name=plugin_config.PLUGIN_NAME,
    version=plugin_config.plugin_version(),
)


@dataclasses.dataclass(frozen=True)
class _CompositionContext:
    hermes_home: pathlib.Path
    api: hermes_api.HermesApi
    runtime_config: plugin_config.PluginRuntimeConfig
    secrets_service: credentials_domain.SecretsService
    file_status: status_store.FileStatusStore
    pairing_service: pairing_domain.PairingService
    turn_hook_bridge: hermes_turn_hooks.HermesTurnHookBridge
    emoji_picker: hermes_emoji.HermesEmojiPicker
    live: live_domain.LiveService


def _utc_now() -> dt.datetime:
    return dt.datetime.now(tz=dt.UTC)


def _now_ms() -> int:
    return chat_domain.datetime_to_epoch_ms(_utc_now())


def _save_standalone(db_path: pathlib.Path, content: str) -> inbox_domain.InboxCard:
    engine = sqlalchemy_db.create_sqlite_engine(db_path)
    try:
        sqlalchemy_db.initialize_schema(engine)
        return inbox_storage.SqlAlchemyInboxStore(engine).add(
            title=None, content=content, created_at_ms=_now_ms()
        )
    except sqlalchemy.exc.SQLAlchemyError as error:
        raise inbox_domain.InboxUnavailableError from error
    finally:
        engine.dispose()


class _ChatPromptReplyPublisher:
    def __init__(self, chat_service_ref: list[chat_domain.ChatService]) -> None:
        self._chat_service_ref = chat_service_ref

    async def publish_reply(self, conversation_id: str, content: str) -> None:
        if not self._chat_service_ref:
            return
        await self._chat_service_ref[0].on_assistant_reply(conversation_id, content)


def _build_inbox(
    store: inbox_domain.InboxStore,
    event_hub: event_broadcaster.SessionEventHub,
    conversation_store: conversations.ConversationStore,
) -> inbox_domain.InboxService:
    async def _conversation_exists(conversation_id: str) -> bool:
        return await conversation_store.get_conversation(conversation_id) is not None

    return inbox_domain.InboxService(
        store=store,
        publish=inbox_rpc.InboxEventPublisher(event_hub, store).publish,
        conversation_exists=_conversation_exists,
        now_ms=_now_ms,
    )


def _build_screen_access(
    engine: sqlalchemy.Engine, event_hub: event_broadcaster.SessionEventHub
) -> tuple[media.Store, screen_domain.ScreenService, phone_service.PhoneControlService]:
    attachments = attachment_store.SqlAlchemyAttachmentStore(
        engine, id_factory=lambda: uuid.uuid4().hex
    )
    queue = session_requests.RequestQueue()
    screens = screen_domain.ScreenService(
        requester=screen_rpc.HubScreenRequester(event_hub),
        queue=queue,
        attachments=attachments,
        next_id=lambda: uuid.uuid4().hex,
    )
    event_hub.set_screen_observer(screens)
    phone = phone_service.PhoneControlService(
        sender=phone_rpc.HubActionSender(event_hub),
        queue=queue,
        next_id=lambda: uuid.uuid4().hex,
    )
    event_hub.set_control_observer(phone)
    return attachments, screens, phone


def _build_prompts(
    event_publisher: event_broadcaster.RpcChatEventPublisher,
    scheduler: event_broadcaster.AsyncioDeltaFlushScheduler,
    reply_publisher: _ChatPromptReplyPublisher,
) -> tuple[prompts_hermes.HermesPromptBridge, prompts_domain.PromptService]:
    bridge = prompts_hermes.HermesPromptBridge()
    service = prompts_domain.PromptService(
        prompts_domain.PromptDependencies(
            clarify_resolver=bridge,
            approval_resolver=bridge,
            slash_confirm_resolver=bridge,
            model_selection_guard=bridge,
            reply_publisher=reply_publisher,
            timer_scheduler=scheduler,
            event_publisher=event_publisher,
            clock=_utc_now,
            id_factory=lambda: uuid.uuid4().hex,
        ),
    )
    return bridge, service


def _build_pushes(
    devices: credentials_domain.SecretsService,
    conversation_store: conversations.ConversationStore,
    scheduler: chat_domain.DeltaFlushScheduler,
    relay: Callable[[], relay_domain.RelayClient | None],
) -> tuple[push_service.PushService, registration.RegistrationService]:
    async def _title(conversation_id: str) -> str | None:
        summary = await conversation_store.get_conversation(
            conversation_id, include_history=False
        )
        return summary.title if summary is not None else None

    async def _send_push(push: push_domain.Push) -> push_domain.Delivery:
        client = relay()
        if client is None:
            return push_domain.Delivery.FAILED
        return await client.send_push(push)

    pushes = push_service.PushService(
        push_service.Dependencies(
            devices=devices,
            cipher=preview.PreviewCipher(secrets.token_bytes),
            send=_send_push,
            title=_title,
            scheduler=scheduler,
            next_id=lambda: uuid.uuid4().hex,
        )
    )
    return pushes, registration.RegistrationService(devices, relay)


def _build_session(
    ctx: _CompositionContext,
    rpc_server: Callable[[rpc_domain.RpcSessionContext], rpc_domain.RpcSessionServer],
    on_connected: Callable[[], None],
    on_device_revoked: Callable[[str], None],
) -> lifecycle_domain.ApolloGatewaySession:
    return lifecycle_domain.ApolloGatewaySession(
        runtime_config=ctx.runtime_config,
        secrets_service=ctx.secrets_service,
        transport_factory=ws_adapter.WebsocketsRelayTransport,
        runtime=relay_domain.RelayRuntime(
            status_sink=ctx.file_status,
            clock=_utc_now,
            sleep=asyncio.sleep,
            pid=os.getpid(),
            on_connected=on_connected,
        ),
        admit_session=session_handler.NoiseRpcSessionHandler(
            secrets_provider=ctx.secrets_service,
            cipher_factory=noiseprotocol_adapter.NoiseProtocolCipherFactory(),
            rpc_server_factory=rpc_server,
            on_device_revoked=on_device_revoked,
            limits=ctx.runtime_config.limits,
            pairing_challenge_provider=ctx.pairing_service,
        ).admit,
    )


def _build_platform_runtime(
    ctx: _CompositionContext,
    dispatcher: chat_domain.ChatTurnDispatcher,
) -> hermes_platform_adapter.PlatformAdapterRuntime:
    flush_scheduler = event_broadcaster.AsyncioDeltaFlushScheduler()
    engine = sqlalchemy_db.create_sqlite_engine(ctx.runtime_config.database_path)
    dedup_store = sqlalchemy_store.SqlAlchemyClientMessageDedupStore(engine)
    search_service = search.SearchService(index=search_index.SqliteMessageIndex(engine))
    history_store = message_store.SqlAlchemyMessageStore(engine)
    conversation_store = hermes_conversation_store.HermesConversationStore(
        ctx.hermes_home,
        persistence=ctx.api.persistence,
        messages=history_store,
        route_cleaner=dispatcher.remove_session_routes
        if isinstance(dispatcher, hermes_platform_adapter.LateBoundTurnDispatcher)
        else None,
    )

    pushes, registrations = _build_pushes(
        ctx.secrets_service,
        conversation_store,
        flush_scheduler,
        lambda: session.relay_client,
    )
    event_hub = event_broadcaster.SessionEventHub(pushes=pushes)
    index = sync_adapter.ConversationIndex(uuid.uuid4().hex)
    event_publisher = event_broadcaster.RpcChatEventPublisher(
        event_hub, invalidate=index.invalidate
    )
    chat_service_ref: list[chat_domain.ChatService] = []
    prompt_bridge, prompt_service = _build_prompts(
        event_publisher, flush_scheduler, _ChatPromptReplyPublisher(chat_service_ref)
    )
    commands_rpc = commands_rpc_adapter.CommandsRpcAdapter(
        command_service=commands_domain.CommandRegistryService(
            catalog=commands_hermes.HermesCommandRegistryAdapter(
                symbols=ctx.api.commands
            ),
        ),
    )
    inbox = _build_inbox(
        inbox_storage.SqlAlchemyInboxStore(engine), event_hub, conversation_store
    )
    bridge = inbox_bridge.InboxBridge(inbox)

    def _on_conversation_deleted(conv_id: str) -> None:
        if chat_service_ref:
            chat_service_ref[0].clear_conversation_state(conv_id)
        prompt_service.clear_conversation_prompts(conv_id)
        pushes.forget(conv_id)

    conversation_service = conversations.ConversationService(
        conversations.ConversationDependencies(
            store=conversation_store,
            event_publisher=event_publisher,
            reads=sqlalchemy_store.SqlAlchemyConversationReadStore(engine),
            emojis=conversations.ConversationEmojis(
                sqlalchemy_store.SqlAlchemyConversationEmojiStore(engine),
                ctx.emoji_picker.choose,
            ),
            clock=_utc_now,
            scheduler=flush_scheduler,
            is_turn_active=lambda conv_id: (
                bool(chat_service_ref) and chat_service_ref[0].has_active_turn(conv_id)
            ),
            on_conversation_deleted=_on_conversation_deleted,
        ),
    )
    attachments, screens, phone = _build_screen_access(engine, event_hub)
    upload_store = upload_buffer.UploadStore(flush_scheduler)
    chat_service = chat_domain.ChatService(
        chat_domain.ChatDependencies(
            dedup_store=dedup_store,
            dispatcher=dispatcher,
            event_publisher=event_publisher,
            messages=history_store,
            attachment_store=attachments,
            create_delta_filter=hermes_media.MediaDeltaFilter,
            clock=_utc_now,
            flush_scheduler=flush_scheduler,
            turn_lifecycle_listener=conversation_service,
            has_active_prompt=prompt_service.has_active_prompt,
            inbox=inbox,
        ),
    )
    chat_service_ref.append(chat_service)
    conversation_rpc_adapter = rpc_adapter.ConversationRpcAdapter(
        conversation_service=conversation_service,
        inbox=inbox,
    )
    event_hub.set_catchup_events_factory(
        stream_snapshot=chat_service.stream_snapshot,
        factory=lambda: event_publisher.build_catchup_events(
            chat_service.snapshot_active_turns(),
            pending_messages=chat_service.pending_messages(),
            timestamp_ms=chat_domain.datetime_to_epoch_ms(_utc_now()),
        ),
    )

    def _build_rpc_server(
        context: rpc_domain.RpcSessionContext,
    ) -> rpc_domain.RpcSessionServer:
        if context.authenticated_device is None:
            handlers = rpc_domain.RpcHandlers(pair_handler=context.pair_handler)
            observer: rpc_domain.SessionEventObserver | None = None
        else:
            sender = chat_domain.AuthenticatedSender(
                device_id=context.authenticated_device.device_id,
                device_name=context.authenticated_device.device_name,
            )
            chat_handler = rpc_adapter.ChatRpcAdapter(
                chat_service=chat_service,
                sender=sender,
            )
            handlers = rpc_domain.RpcHandlers(
                pair_handler=context.pair_handler,
                send_handler=chat_handler,
                get_attachment_handler=chat_handler,
                stop_handler=chat_handler,
                cancel_queued_handler=chat_handler,
                sync_handler=sync_adapter.SyncSession(
                    index=index,
                    service=conversation_service,
                    inbox=inbox,
                    prompts=prompt_service.list_active_prompts,
                ),
                read_conversation_handler=conversation_rpc_adapter,
                rename_handler=conversation_rpc_adapter,
                delete_handler=conversation_rpc_adapter,
                history_handler=rpc_adapter.HistoryRpcAdapter(
                    history_service=history.HistoryService(store=history_store)
                ),
                search_handler=rpc_adapter.SearchRpcAdapter(
                    search_service=search_service
                ),
                respond_handler=prompts_rpc_adapter.PromptRpcAdapter(
                    prompt_service=prompt_service
                ),
                commands_handler=commands_rpc,
                read_inbox_handler=inbox_rpc.InboxRpcAdapter(inbox),
                push_handler=push_rpc.PushRpcAdapter(
                    context.authenticated_device, registrations, pushes.acknowledge
                ),
                share_screen_handler=screen_rpc.ScreenRpcAdapter(screens),
                report_phone_action_handler=phone_rpc.PhoneRpcAdapter(phone),
                live_handler=live_rpc.LiveRpcAdapter(ctx.live),
            )
            observer = event_hub
        rpc_service = rpc_domain.CoreRpcService(
            plugin_version=PLUGIN_METADATA.version,
            handlers=handlers,
        )
        return jsonrpc_adapter.JsonRpcNoiseServer(
            rpc_service,
            event_observer=observer,
            uploads=upload_store.connect(context.authenticated_device.device_id)
            if context.authenticated_device
            else None,
            max_pending_pushes=ctx.runtime_config.limits.max_pending_pushes,
        )

    def _connected(loop: asyncio.AbstractEventLoop) -> None:
        ctx.turn_hook_bridge.bind(
            loop,
            chat_service,
            running_agent=dispatcher.running_agent
            if isinstance(dispatcher, hermes_platform_adapter.LateBoundTurnDispatcher)
            else None,
        )
        bridge.start(loop)

    def _disconnected() -> None:
        bridge.stop()
        ctx.turn_hook_bridge.unbind(chat_service)

    def _close_resources() -> None:
        conversation_service.close()
        pushes.close()
        upload_store.close()
        flush_scheduler.close()
        dedup_store.close()

    session = _build_session(
        ctx, _build_rpc_server, pushes.retry_dismissals, upload_store.discard
    )
    return hermes_platform_adapter.PlatformAdapterRuntime(
        session=session,
        chat_service=chat_service,
        stop_anchor_id_factory=lambda: uuid.uuid4().hex,
        turn_hook_bridge=ctx.turn_hook_bridge,
        private_dir=ctx.runtime_config.data_dir.resolve(),
        prompt_service=prompt_service,
        prompt_bridge=prompt_bridge,
        inbox=inbox,
        on_connected=_connected,
        on_disconnected=_disconnected,
        close_resources=_close_resources,
        suggest_emoji=conversation_service.suggest_emoji,
        screens=screens,
        phone=phone,
    )


def _compose_surfaces(
    api: hermes_api.HermesApi,
    env: Mapping[str, str],
    ctx: hermes_adapter.HermesPluginContext,
    request_signed_in: Callable[..., Any] | None,
) -> hermes_adapter.HermesSurfaces:
    default_home = hermes_adapter.default_hermes_home()
    hermes_home = plugin_config.resolve_hermes_home(env, default_home)
    runtime_config = plugin_config.resolve_runtime_config(
        env,
        default_home,
        default_data_dir=hermes_adapter.default_plugin_data_dir(),
    )
    key_generator = crypto_adapter.X25519KeyPairGenerator()
    secrets_repo = file_store.FileSecretsRepository(
        runtime_config.secrets_path,
        key_generator,
    )
    secrets_service = credentials_domain.SecretsService(
        repository=secrets_repo,
        lock=secrets_repo.lock,
        key_generator=key_generator,
        clock=_utc_now,
    )
    file_status = status_store.FileStatusStore(runtime_config.status_path)
    pairing_token_store = pairing_file_store.FilePairingTokenStore(
        runtime_config.pairing_challenge_path,
    )
    random_bytes = pairing_file_store.SecretsRandomBytesGenerator()
    qr_renderer = qr_adapter.QrcodeTerminalRenderer()
    has_relay_setting = plugin_config.APOLLO_RELAY_URL_ENV in env

    def _resolve_relay() -> relay_domain.RelayConfig | None:
        if has_relay_setting:
            return runtime_config.relay_config
        snapshot, running = file_status.read_status()
        if running and snapshot is not None:
            return runtime_config.relay_for(snapshot.relay_url)
        return None

    pairing_service = pairing_domain.PairingService(
        secrets_service=secrets_service,
        token_store=pairing_token_store,
        clock=_utc_now,
        random_bytes=random_bytes,
        relay_resolver=_resolve_relay,
    )
    turn_hook_bridge = hermes_turn_hooks.HermesTurnHookBridge(
        session_resolver=hermes_persistence.SessionResolver(
            hermes_home, persistence=api.persistence
        ),
    )
    composition_ctx = _CompositionContext(
        hermes_home=hermes_home,
        api=api,
        runtime_config=runtime_config,
        secrets_service=secrets_service,
        file_status=file_status,
        pairing_service=pairing_service,
        turn_hook_bridge=turn_hook_bridge,
        emoji_picker=hermes_emoji.HermesEmojiPicker(ctx),
        live=live_domain.LiveService(
            live_calls.build_calls(
                dev_address=runtime_config.live_dev_address,
                request_signed_in=request_signed_in,
                hermes_version=api.version,
                get_setting=ctx.get_config,
                now_ms=_now_ms,
            )
        ),
    )
    return hermes_adapter.HermesSurfaces(
        runtime_config=runtime_config,
        platform_runtime_factory=lambda dispatcher: _build_platform_runtime(
            composition_ctx,
            dispatcher,
        ),
        status_reporter_factory=lambda: status_domain.StatusService(
            runtime_config=runtime_config,
            secrets_loader=secrets_service,
            status_reader=file_status,
        ),
        pairing_controller_factory=lambda: pairing_service,
        qr_renderer=qr_renderer,
        standalone_sender=inbox_hermes.StandaloneInboxSender(
            lambda text: _save_standalone(runtime_config.database_path, text),
        ),
        turn_hook_bridge=turn_hook_bridge,
    )


def register(
    ctx: hermes_adapter.HermesPluginContext,
    *,
    request_signed_in: Callable[..., Any] | None = None,
) -> lifecycle_domain.RegistrationStatus:
    api = hermes_api.load()
    lifecycle = lifecycle_domain.PluginLifecycle(PLUGIN_METADATA)
    registrar = hermes_adapter.HermesLifecycleAdapter(ctx)
    status = lifecycle.activate(registrar)
    surfaces = _compose_surfaces(api, os.environ, ctx, request_signed_in)
    hermes_adapter.register_hermes_surfaces(ctx, surfaces)
    return status
