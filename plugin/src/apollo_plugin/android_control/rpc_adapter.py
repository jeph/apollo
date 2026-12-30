from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import wire_models

if TYPE_CHECKING:
    from apollo_plugin.android_control import domain, service
    from apollo_plugin.chat import event_broadcaster


class HubActionSender:
    def __init__(self, hub: event_broadcaster.SessionEventHub) -> None:
        self._hub = hub

    def send(
        self, request_id: str, conversation_id: str, action: domain.Action
    ) -> rpc_domain.EventSender | None:
        if not self._hub.can_control_android(conversation_id):
            return None
        payload = wire_models.AndroidActionEventParams(
            request_id=request_id,
            conversation_id=conversation_id,
            action=wire_models.android_action_from_domain(action),
        )
        return self._hub.send_to_screen(
            conversation_id,
            rpc_domain.EVENT_ANDROID_ACTION,
            payload.model_dump(mode="json"),
        )


class AndroidRpcAdapter:
    def __init__(self, android_control: service.AndroidControlService) -> None:
        self._android_control = android_control

    async def handle_report_android_action(
        self,
        session: rpc_domain.EventSender,
        request: rpc_domain.ReportAndroidActionRequest,
    ) -> None:
        self._android_control.report(session, request.request_id, request.report)
