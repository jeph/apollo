from __future__ import annotations

import dataclasses

from apollo_plugin.chat import conversations, history, search
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.inbox import domain as inbox_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import wire_models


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
                    inbox_card_id=request.inbox_card_id,
                    attachments=request.attachments,
                    can_show_screen=request.can_show_screen,
                    can_control_phone=request.can_control_phone,
                    from_live=request.from_live,
                    call_context=request.call_context,
                    spoken_lines=request.spoken_lines,
                ),
                sender=self._sender,
            )
        except inbox_domain.CardNotFoundError as exc:
            raise rpc_domain.NotFoundError(str(exc)) from exc
        except inbox_domain.ReplyConflictError as exc:
            raise rpc_domain.ConflictError(str(exc)) from exc
        except chat_domain.InvalidChatParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        except chat_domain.GatewayUnavailableError as exc:
            raise rpc_domain.GatewayUnavailableError(exc.details) from exc

        return rpc_domain.SendResponse(
            conversation_id=result.conversation_id,
            client_message_id=result.client_message_id,
            deduplicated=result.deduplicated,
            pending=result.pending,
            attachments=result.attachments,
        )

    async def handle_get_attachment(
        self,
        request: rpc_domain.GetAttachmentRequest,
    ) -> rpc_domain.GetAttachmentResponse:
        try:
            chunk = await self._chat_service.download_attachment(
                request.id, request.offset
            )
        except chat_domain.GatewayUnavailableError as exc:
            raise rpc_domain.GatewayUnavailableError(exc.details) from exc
        if chunk is None:
            msg = "attachment not found"
            raise rpc_domain.NotFoundError(msg)
        return rpc_domain.GetAttachmentResponse(
            data=chunk.data, file_sha256=chunk.file_sha256
        )

    async def handle_cancel_queued(
        self, request: rpc_domain.CancelQueuedRequest
    ) -> rpc_domain.CancelQueuedResponse:
        try:
            cancelled = await self._chat_service.cancel_queued(
                request.conversation_id, request.client_message_id, sender=self._sender
            )
        except chat_domain.InvalidChatParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        except chat_domain.GatewayUnavailableError as exc:
            raise rpc_domain.GatewayUnavailableError(exc.details) from exc
        return rpc_domain.CancelQueuedResponse(cancelled)

    async def handle_add_spoken_lines(
        self, request: rpc_domain.AddSpokenLinesRequest
    ) -> rpc_domain.AddSpokenLinesResponse:
        try:
            added = await self._chat_service.add_spoken_lines(
                request.conversation_id, request.lines
            )
        except chat_domain.InvalidChatParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        except chat_domain.GatewayUnavailableError as exc:
            raise rpc_domain.GatewayUnavailableError(exc.details) from exc
        return rpc_domain.AddSpokenLinesResponse(added)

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
        inbox: inbox_domain.InboxService,
    ) -> None:
        self._conversation_service = conversation_service
        self._inbox = inbox

    async def handle_read_conversation(
        self, request: rpc_domain.ReadConversationRequest
    ) -> rpc_domain.ReadConversationResponse:
        try:
            result = await self._conversation_service.read_conversation(
                request.conversation_id, request.through_id
            )
        except chat_domain.InvalidChatParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        except conversations.ConversationNotFoundError as exc:
            raise rpc_domain.NotFoundError(exc.details) from exc
        except chat_domain.GatewayUnavailableError as exc:
            raise rpc_domain.GatewayUnavailableError(exc.details) from exc
        return rpc_domain.ReadConversationResponse(
            result.conversation_id, result.through_id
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

        if result.deleted:
            await self._inbox.unlink_conversation(result.conversation_id)
        return rpc_domain.DeleteResponse(
            conversation_id=result.conversation_id,
            deleted=result.deleted,
        )


class HistoryRpcAdapter:
    def __init__(
        self,
        *,
        history_service: history.HistoryService,
    ) -> None:
        self._history_service = history_service

    async def handle_history(
        self,
        request: rpc_domain.HistoryRequest,
    ) -> rpc_domain.HistoryResponse:
        try:
            page = await self._history_service.get_history(
                history.HistoryRequest(
                    conversation_id=request.conversation_id,
                    after_id=request.after_id,
                    before_id=request.before_id,
                    limit=request.limit,
                    fingerprint=request.fingerprint,
                ),
            )
        except chat_domain.InvalidChatParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        except conversations.ConversationNotFoundError as exc:
            raise rpc_domain.NotFoundError(exc.details) from exc
        except chat_domain.GatewayUnavailableError as exc:
            raise rpc_domain.GatewayUnavailableError(exc.details) from exc

        response = _history_response(page)
        while not wire_models.fits_page(
            wire_models.history_result_from_domain(response)
        ):
            count = len(page.messages) // 2
            if count == 0:
                msg = "A single history message exceeds the transport limit"
                raise rpc_domain.GatewayUnavailableError(msg)
            messages = (
                page.messages[:count]
                if request.after_id is not None
                else page.messages[-count:]
            )
            page = dataclasses.replace(
                page,
                messages=messages,
                has_more=True,
                fingerprint=history.compute_page_fingerprint(messages),
            )
            response = _history_response(page)
        return response


class SearchRpcAdapter:
    def __init__(self, *, search_service: search.SearchService) -> None:
        self._search_service = search_service

    async def handle_search(
        self, request: rpc_domain.SearchRequest
    ) -> rpc_domain.SearchResponse:
        try:
            page = await self._search_service.search(
                request.query, before_id=request.before_id
            )
        except chat_domain.GatewayUnavailableError as exc:
            raise rpc_domain.GatewayUnavailableError(exc.details) from exc
        return rpc_domain.SearchResponse(page.matches, has_more=page.has_more)


def _history_response(page: history.HistoryPage) -> rpc_domain.HistoryResponse:
    return rpc_domain.HistoryResponse(
        conversation_id=page.conversation_id,
        messages=tuple(
            rpc_domain.HistoryMessage(
                message_id=item.message_id,
                role=rpc_domain.MessageRole(item.role.value),
                content=item.content,
                timestamp_ms=item.timestamp_ms,
                client_message_id=item.client_message_id,
                merged_client_message_ids=item.merged_client_message_ids,
                steering_lines=item.steering_lines,
                spoken_lines=item.spoken_lines,
                attachments=item.attachments,
                steps=tuple(
                    rpc_domain.ActivityStep(
                        step_id=step.step_id,
                        kind=rpc_domain.StepKind(step.kind.value),
                        status=rpc_domain.StepStatus(step.status.value),
                        timestamp_ms=step.timestamp_ms,
                        duration_ms=step.duration_ms,
                        text=step.text,
                        tool_name=step.tool_name,
                        arguments=step.arguments,
                        result=step.result,
                        error=step.error,
                    )
                    for step in item.steps
                ),
            )
            for item in page.messages
        ),
        has_more=page.has_more,
        unchanged=page.unchanged,
        fingerprint=page.fingerprint,
    )
