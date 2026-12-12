from __future__ import annotations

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
