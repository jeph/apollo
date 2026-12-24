from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import wire_models

if TYPE_CHECKING:
    from apollo_plugin.chat import event_broadcaster
    from apollo_plugin.phone import domain, service


class HubActionSender:
    def __init__(self, hub: event_broadcaster.SessionEventHub) -> None:
        self._hub = hub

    def send(
        self, request_id: str, conversation_id: str, action: domain.Action
    ) -> rpc_domain.EventSender | None:
        if not self._hub.can_control_phone(conversation_id):
            return None
        payload = wire_models.PhoneActionEventParams(
            request_id=request_id,
            conversation_id=conversation_id,
            action=wire_models.phone_action_from_domain(action),
        )
        return self._hub.send_to_screen(
            conversation_id,
            rpc_domain.EVENT_PHONE_ACTION,
            payload.model_dump(mode="json"),
        )


class PhoneRpcAdapter:
    def __init__(self, phone: service.PhoneControlService) -> None:
        self._phone = phone

    async def handle_report_phone_action(
        self,
        session: rpc_domain.EventSender,
        request: rpc_domain.ReportPhoneActionRequest,
    ) -> rpc_domain.ReportPhoneActionResponse:
        accepted = self._phone.report(session, request.request_id, request.report)
        return rpc_domain.ReportPhoneActionResponse(accepted)
