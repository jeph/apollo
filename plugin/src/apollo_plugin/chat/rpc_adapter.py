from __future__ import annotations

import contextlib
import dataclasses
from typing import TYPE_CHECKING

from apollo_plugin.chat import conversations, history, search
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.inbox import domain as inbox_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import wire_models

if TYPE_CHECKING:
    from collections.abc import Generator


@contextlib.contextmanager
def _rpc_errors() -> Generator[None, None, None]:
    try:
        yield
    except chat_domain.InvalidChatParamsError as exc:
        raise rpc_domain.InvalidParamsError(exc.details) from exc
    except (
        conversations.ConversationNotFoundError,
        inbox_domain.CardNotFoundError,
    ) as exc:
        raise rpc_domain.NotFoundError(str(exc)) from exc
    except (
        conversations.ConversationConflictError,
        inbox_domain.ReplyConflictError,
    ) as exc:
        raise rpc_domain.ConflictError(str(exc)) from exc
    except chat_domain.ChatError as exc:
        raise rpc_domain.GatewayUnavailableError(exc.details) from exc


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
        with _rpc_errors():
            result = await self._chat_service.send_message(
                chat_domain.InboundChatMessage(
                    conversation_id=request.conversation_id,
                    client_message_id=request.client_message_id,
                    text=request.text,
                    sender=self._sender,
                    attachments=request.attachments,
                    screen_platform=request.screen_platform,
                    can_control_android=request.can_control_android,
                    from_live=request.from_live,
                    was_typed=request.was_typed,
                    call_context=request.call_context,
                    spoken_lines=request.spoken_lines,
                ),
                inbox_card_id=request.inbox_card_id,
            )

        return rpc_domain.SendResponse(
            deduplicated=result.deduplicated,
            pending=result.pending,
            attachments=result.attachments,
        )

    async def handle_get_attachment(
        self,
        request: rpc_domain.GetAttachmentRequest,
    ) -> rpc_domain.GetAttachmentResponse:
        with _rpc_errors():
            chunk = await self._chat_service.download_attachment(
                request.id, request.offset
            )
        if chunk is None:
            msg = "attachment not found"
            raise rpc_domain.NotFoundError(msg)
        return rpc_domain.GetAttachmentResponse(
            data=chunk.data, file_sha256=chunk.file_sha256
        )

    async def handle_cancel_queued(
        self, request: rpc_domain.CancelQueuedRequest
    ) -> rpc_domain.CancelQueuedResponse:
        with _rpc_errors():
            cancelled = await self._chat_service.cancel_queued(
                request.conversation_id, request.client_message_id, sender=self._sender
            )
        return rpc_domain.CancelQueuedResponse(cancelled)

    async def handle_add_spoken_lines(
        self, request: rpc_domain.AddSpokenLinesRequest
    ) -> rpc_domain.AddSpokenLinesResponse:
        with _rpc_errors():
            message_id = await self._chat_service.add_spoken_lines(
                request.conversation_id,
                request.lines,
                client_message_id=request.client_message_id,
            )
        return rpc_domain.AddSpokenLinesResponse(message_id)

    async def handle_stop(
        self,
        request: rpc_domain.StopRequest,
    ) -> rpc_domain.StopResponse:
        with _rpc_errors():
            stopped = await self._chat_service.stop_turn(
                request.conversation_id, sender=self._sender
            )

        return rpc_domain.StopResponse(stopped=stopped)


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
    ) -> None:
        with _rpc_errors():
            await self._conversation_service.read_conversation(
                request.conversation_id, request.through_id
            )

    async def handle_rename(
        self,
        request: rpc_domain.RenameRequest,
    ) -> rpc_domain.RenameResponse:
        with _rpc_errors():
            title = await self._conversation_service.rename_conversation(
                request.conversation_id, request.title
            )

        return rpc_domain.RenameResponse(title=title)

    async def handle_delete(
        self,
        request: rpc_domain.DeleteRequest,
    ) -> None:
        with _rpc_errors():
            deleted = await self._conversation_service.delete_conversation(
                request.conversation_id
            )

        if deleted:
            await self._inbox.unlink_conversation(request.conversation_id)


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
        with _rpc_errors():
            page = await self._history_service.get_history(
                history.HistoryRequest(**vars(request))
            )

        response = _history_response(page)
        while not wire_models.fits_page(
            wire_models.from_domain(wire_models.HistoryResult, response)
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
            page = dataclasses.replace(page, messages=messages, has_more=True)
            response = _history_response(page)
        return response


class SearchRpcAdapter:
    def __init__(self, *, search_service: search.SearchService) -> None:
        self._search_service = search_service

    async def handle_search(
        self, request: rpc_domain.SearchRequest
    ) -> rpc_domain.SearchResponse:
        with _rpc_errors():
            page = await self._search_service.search(
                request.query, before_id=request.before_id
            )
        return rpc_domain.SearchResponse(page.matches, has_more=page.has_more)


def _history_response(page: history.HistoryPage) -> rpc_domain.HistoryResponse:
    return rpc_domain.HistoryResponse(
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
                is_unfinished=item.is_unfinished,
                attachments=item.attachments,
                steps=tuple(
                    rpc_domain.ActivityStep(
                        step_id=step.step_id,
                        kind=rpc_domain.StepKind(step.kind.value),
                        status=rpc_domain.StepStatus(step.status.value),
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
    )
