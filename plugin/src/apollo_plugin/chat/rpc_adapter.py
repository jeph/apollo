from __future__ import annotations

from apollo_plugin.chat import conversations
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.rpc import domain as rpc_domain


class ChatRpcAdapter:
    def __init__(
        self,
        *,
        chat_service: chat_domain.ChatService,
        sender: chat_domain.AuthenticatedSender,
    ) -> None:
        self._chat_service = chat_service
        self._sender = sender

    async def handle_send(
        self,
        request: rpc_domain.SendRequest,
    ) -> rpc_domain.SendResponse:
        try:
            result = await self._chat_service.send_message(
                chat_domain.SendMessageRequest(
                    conversation_id=request.conversation_id,
                    client_message_id=request.client_message_id,
                    text=request.text,
                ),
                sender=self._sender,
            )
        except chat_domain.InvalidChatParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        except chat_domain.GatewayUnavailableError as exc:
            raise rpc_domain.GatewayUnavailableError(exc.details) from exc

        return rpc_domain.SendResponse(
            conversation_id=result.conversation_id,
            client_message_id=result.client_message_id,
            deduplicated=result.deduplicated,
        )

    async def handle_stop(
        self,
        request: rpc_domain.StopRequest,
    ) -> rpc_domain.StopResponse:
        try:
            result = await self._chat_service.stop_turn(
                chat_domain.StopTurnRequest(conversation_id=request.conversation_id),
                sender=self._sender,
            )
        except chat_domain.InvalidChatParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        except chat_domain.GatewayUnavailableError as exc:
            raise rpc_domain.GatewayUnavailableError(exc.details) from exc

        return rpc_domain.StopResponse(
            conversation_id=result.conversation_id,
            stopped=result.stopped,
        )


class ConversationRpcAdapter:
    def __init__(
        self,
        *,
        conversation_service: conversations.ConversationService,
    ) -> None:
        self._conversation_service = conversation_service

    async def handle_sync(
        self,
        request: rpc_domain.SyncRequest,
    ) -> rpc_domain.SyncResponse:
        del request
        try:
            summaries = await self._conversation_service.sync_conversations()
        except chat_domain.GatewayUnavailableError as exc:
            raise rpc_domain.GatewayUnavailableError(exc.details) from exc
        return rpc_domain.SyncResponse(
            conversations=tuple(
                rpc_domain.ConversationSummary(
                    conversation_id=item.conversation_id,
                    title=item.title,
                    title_source=(
                        rpc_domain.ConversationTitleSource(item.title_source.value)
                        if item.title_source is not None
                        else None
                    ),
                    latest_message_id=item.latest_message_id,
                    created_at_ms=item.created_at_ms,
                    updated_at_ms=item.updated_at_ms,
                )
                for item in summaries
            ),
        )

    async def handle_rename(
        self,
        request: rpc_domain.RenameRequest,
    ) -> rpc_domain.RenameResponse:
        try:
            result = await self._conversation_service.rename_conversation(
                conversations.RenameConversationRequest(
                    conversation_id=request.conversation_id,
                    title=request.title,
                ),
            )
        except chat_domain.InvalidChatParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        except conversations.ConversationNotFoundError as exc:
            raise rpc_domain.NotFoundError(exc.details) from exc
        except conversations.ConversationConflictError as exc:
            raise rpc_domain.ConflictError(exc.details) from exc
        except chat_domain.GatewayUnavailableError as exc:
            raise rpc_domain.GatewayUnavailableError(exc.details) from exc

        return rpc_domain.RenameResponse(
            conversation_id=result.conversation_id,
            title=result.title,
            title_source=rpc_domain.ConversationTitleSource(result.title_source.value),
        )

    async def handle_delete(
        self,
        request: rpc_domain.DeleteRequest,
    ) -> rpc_domain.DeleteResponse:
        try:
            result = await self._conversation_service.delete_conversation(
                conversations.DeleteConversationRequest(
                    conversation_id=request.conversation_id,
                ),
            )
        except chat_domain.InvalidChatParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        except conversations.ConversationConflictError as exc:
            raise rpc_domain.ConflictError(exc.details) from exc
        except chat_domain.GatewayUnavailableError as exc:
            raise rpc_domain.GatewayUnavailableError(exc.details) from exc

        return rpc_domain.DeleteResponse(
            conversation_id=result.conversation_id,
            deleted=result.deleted,
        )
