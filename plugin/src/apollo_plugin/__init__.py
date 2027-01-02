from __future__ import annotations

import asyncio
import dataclasses
import datetime as dt
import functools
import os
import secrets
import uuid
from typing import TYPE_CHECKING, Any

import sqlalchemy.exc

from apollo_plugin import config as plugin_config
from apollo_plugin.android_control import rpc_adapter as android_rpc
from apollo_plugin.android_control import service as android_service
from apollo_plugin.chat import (
    attachment_store,
    conversations,
    event_broadcaster,
    hermes_busy,
    hermes_conversation_store,
    hermes_emoji,
    hermes_media,
    hermes_platform_adapter,
    hermes_turn_hooks,
    history,
    live_reader,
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
from apollo_plugin.live import composition as live_composition
from apollo_plugin.live import domain as live_domain
from apollo_plugin.live import rpc_adapter as live_rpc
from apollo_plugin.noise import noiseprotocol_adapter
from apollo_plugin.pairing import domain as pairing_domain
from apollo_plugin.pairing import file_store as pairing_file_store
from apollo_plugin.pairing import qr_adapter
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
    from collections.abc import Awaitable, Callable, Mapping

    from apollo_plugin.chat import attachments as media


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


def _open_database(db_path: pathlib.Path) -> sqlalchemy.Engine:
    engine = sqlalchemy_db.create_sqlite_engine(db_path)
    sqlalchemy_db.initialize_schema(engine, now_ms=_now_ms)
    return engine


def _save_standalone(db_path: pathlib.Path, content: str) -> inbox_domain.InboxCard:
    engine = sqlalchemy_db.create_sqlite_engine(db_path)
    try:
        sqlalchemy_db.initialize_schema(engine, now_ms=_now_ms)
        return inbox_storage.SqlAlchemyInboxStore(engine).add(
            title=None, content=content, created_at_ms=_now_ms()
        )
    except sqlalchemy.exc.SQLAlchemyError as error:
        raise inbox_domain.InboxUnavailableError from error
    finally:
        engine.dispose()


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
) -> tuple[
    media.Store, screen_domain.ScreenService, android_service.AndroidControlService
]:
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
    event_hub.add_observer(screens, lambda shown: shown.screen_conversation_id)
    android_control = android_service.AndroidControlService(
        sender=android_rpc.HubActionSender(event_hub),
        queue=queue,
        next_id=lambda: uuid.uuid4().hex,
    )
    event_hub.add_observer(
        android_control, lambda shown: shown.controlled_conversation_id
    )
    return attachments, screens, android_control


def _build_prompts(
    event_publisher: event_broadcaster.RpcChatEventPublisher,
    scheduler: event_broadcaster.AsyncioDeltaFlushScheduler,
    publish_reply: Callable[[str, str], Awaitable[object]],
) -> tuple[prompts_hermes.HermesPromptBridge, prompts_domain.PromptService]:
    bridge = prompts_hermes.HermesPromptBridge()
    service = prompts_domain.PromptService(
        prompts_domain.PromptDependencies(
            clarify_resolver=bridge,
            approval_resolver=bridge,
            slash_confirm_resolver=bridge,
            model_selection_guard=bridge,
            publish_reply=publish_reply,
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
        summary = await conversation_store.get_conversation(conversation_id)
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
    rpc_server: Callable[
        [rpc_domain.RpcSessionContext, rpc_domain.EncryptedMessageChannel],
        rpc_domain.RpcSessionServer,
    ],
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
    adapter: hermes_platform_adapter.ApolloAdapterMixin,
) -> hermes_platform_adapter.PlatformAdapterRuntime:
    flush_scheduler = event_broadcaster.AsyncioDeltaFlushScheduler()
    engine = _open_database(ctx.runtime_config.database_path)
    dedup_store = sqlalchemy_store.SqlAlchemyClientMessageDedupStore(engine)
    search_service = search.SearchService(index=search_index.SqliteMessageIndex(engine))
    history_store = message_store.SqlAlchemyMessageStore(engine)
    conversation_store = hermes_conversation_store.HermesConversationStore(
        ctx.hermes_home,
        persistence=ctx.api.persistence,
        messages=history_store,
        route_cleaner=adapter.remove_session_routes,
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

    async def _publish_reply(conversation_id: str, content: str) -> None:
        await chat_service.on_assistant_reply(conversation_id, content)

    prompt_bridge, prompt_service = _build_prompts(
        event_publisher, flush_scheduler, _publish_reply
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

    def _is_turn_active(conv_id: str) -> bool:
        return chat_service.has_active_turn(conv_id)

    def _on_conversation_deleted(conv_id: str) -> None:
        chat_service.clear_conversation_state(conv_id)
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
            is_turn_active=_is_turn_active,
            on_conversation_deleted=_on_conversation_deleted,
        ),
    )
    attachments, screens, android_control = _build_screen_access(engine, event_hub)
    upload_store = upload_buffer.UploadStore(flush_scheduler)
    chat_service = chat_domain.ChatService(
        chat_domain.ChatDependencies(
            dedup_store=dedup_store,
            dispatcher=adapter,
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
    conversation_rpc_adapter = rpc_adapter.ConversationRpcAdapter(
        conversation_service=conversation_service,
        inbox=inbox,
    )
    history_rpc = rpc_adapter.HistoryRpcAdapter(
        history_service=history.HistoryService(store=history_store)
    )
    search_rpc = rpc_adapter.SearchRpcAdapter(search_service=search_service)
    prompts_rpc = prompts_rpc_adapter.PromptRpcAdapter(prompt_service=prompt_service)
    live = live_rpc.LiveRpcAdapter(
        ctx.live, live_reader.HistoryChatReader(history_store)
    )
    event_hub.set_catchup_events_factory(
        stream_snapshot=chat_service.stream_snapshot,
        factory=lambda: event_publisher.build_catchup_events(
            chat_service.snapshot_active_turns(),
            pending_messages=chat_service.pending_messages(),
        ),
    )

    def _build_rpc_server(
        context: rpc_domain.RpcSessionContext,
        channel: rpc_domain.EncryptedMessageChannel,
    ) -> rpc_domain.RpcSessionServer:
        device = context.authenticated_device
        if device is None:
            return jsonrpc_adapter.JsonRpcNoiseSession(
                channel,
                rpc_domain.RpcHandlers(pair=context.pair),
                max_pending_pushes=ctx.runtime_config.limits.max_pending_pushes,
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
            prompts=prompt_service.list_active_prompts,
        )
        push = push_rpc.PushRpcAdapter(
            device, registrations, event_hub.acknowledge_notice, pushes.leave_unread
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
                read_conversation=conversation_rpc_adapter.handle_read_conversation,
                rename=conversation_rpc_adapter.handle_rename,
                delete=conversation_rpc_adapter.handle_delete,
                history=history_rpc.handle_history,
                search=search_rpc.handle_search,
                respond=prompts_rpc.handle_respond,
                commands=commands_rpc.handle_commands,
                read_inbox=inbox_rpc.InboxRpcAdapter(inbox).handle_read_inbox,
                begin_push=push.handle_begin_push,
                confirm_push=push.handle_confirm_push,
                clear_push=push.handle_clear_push,
                ack=push.handle_ack,
                share_screen=screen_rpc.ScreenRpcAdapter(screens).handle_share_screen,
                report_android_action=android_rpc.AndroidRpcAdapter(
                    android_control
                ).handle_report_android_action,
                start_live=live.handle_start_live,
                start_pilot=live.handle_start_pilot,
                live_status=live.handle_live_status,
                check_telling=live.handle_check_telling,
            ),
            event_observer=push_rpc.TellingObserver(
                event_hub, pushes, device.device_id
            ),
            uploads=upload_store.connect(device.device_id),
            max_pending_pushes=ctx.runtime_config.limits.max_pending_pushes,
        )

    def _connected(loop: asyncio.AbstractEventLoop) -> None:
        ctx.turn_hook_bridge.bind(
            loop,
            chat_service,
            running_agent=functools.partial(hermes_busy.agent_for_stream, adapter),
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
        scheduler=flush_scheduler,
        suggest_emoji=conversation_service.suggest_emoji,
        screens=screens,
        android_control=android_control,
    )


def _compose_surfaces(
    api: hermes_api.HermesApi,
    env: Mapping[str, str],
    ctx: hermes_adapter.HermesPluginContext,
    request_signed_in: Callable[..., Any] | None,
) -> hermes_adapter.HermesSurfaces:
    hermes_home = hermes_adapter.default_hermes_home()
    runtime_config = plugin_config.resolve_runtime_config(
        env, hermes_adapter.default_plugin_data_dir()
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
        random_bytes=secrets.token_bytes,
        relay_resolver=_resolve_relay,
    )
    turn_hook_bridge = hermes_turn_hooks.HermesTurnHookBridge(
        detached_fork_origin=api.detached_fork_origin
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
        live=live_composition.build_service(
            dev_address=runtime_config.live_dev_address,
            request_signed_in=request_signed_in,
            hermes_version=api.version,
            get_setting=ctx.get_config,
            now_ms=_now_ms,
        ),
    )
    return hermes_adapter.HermesSurfaces(
        runtime_config=runtime_config,
        platform_runtime_factory=functools.partial(
            _build_platform_runtime, composition_ctx
        ),
        status_reporter_factory=lambda: status_domain.StatusService(
            runtime_config=runtime_config,
            secrets_loader=secrets_service,
            status_reader=file_status,
        ),
        pairing_controller_factory=lambda: pairing_service,
        render_qr=qr_adapter.render_terminal,
        standalone_sender=inbox_hermes.StandaloneInboxSender(
            lambda text: _save_standalone(runtime_config.database_path, text),
        ),
        turn_hook_bridge=turn_hook_bridge,
    )


def register(
    ctx: hermes_adapter.HermesPluginContext,
    *,
    request_signed_in: Callable[..., Any] | None = None,
) -> None:
    api = hermes_api.load()
    surfaces = _compose_surfaces(api, os.environ, ctx, request_signed_in)
    hermes_adapter.register_hermes_surfaces(ctx, surfaces)
