from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import wire_models
from apollo_plugin.screen import domain

if TYPE_CHECKING:
    from apollo_plugin.chat import event_broadcaster


class HubScreenRequester:
    def __init__(self, hub: event_broadcaster.SessionEventHub) -> None:
        self._hub = hub

    def request(
        self, request_id: str, conversation_id: str, *, picture: bool
    ) -> domain.AskedPhone | None:
        can_control_phone = self._hub.can_control_phone(conversation_id)
        payload = wire_models.ScreenRequestEventParams(
            request_id=request_id,
            conversation_id=conversation_id,
            picture=picture or not can_control_phone,
            elements=can_control_phone,
        )
        session = self._hub.send_to_screen(
            conversation_id,
            rpc_domain.EVENT_SCREEN_REQUEST,
            payload.model_dump(mode="json"),
        )
        if session is None:
            return None
        return domain.AskedPhone(session, can_control_phone)


class ScreenRpcAdapter:
    def __init__(self, screens: domain.ScreenService) -> None:
        self._screens = screens

    async def handle_share_screen(
        self, session: rpc_domain.EventSender, request: rpc_domain.ShareScreenRequest
    ) -> rpc_domain.ShareScreenResponse:
        accepted = self._screens.share(session, request.request_id, request.answer)
        return rpc_domain.ShareScreenResponse(accepted)
