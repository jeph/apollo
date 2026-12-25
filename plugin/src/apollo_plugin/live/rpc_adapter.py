from __future__ import annotations

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.live import domain
from apollo_plugin.rpc import domain as rpc_domain


class LiveRpcAdapter:
    def __init__(self, live: domain.LiveService) -> None:
        self._live = live

    @property
    def can_start_live(self) -> bool:
        return self._live.can_start

    async def handle_start_live(
        self, request: rpc_domain.StartLiveRequest
    ) -> rpc_domain.StartLiveResponse:
        offer = domain.Offer(
            conversation_id=request.conversation_id,
            sdp=request.offer_sdp,
            voice=request.voice,
            language=request.language,
            time_zone=request.time_zone,
            agent_name=request.agent_name or domain.DEFAULT_AGENT_NAME,
        )
        try:
            call = await self._live.start(offer)
        except chat_domain.InvalidChatParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        except domain.LiveError as exc:
            raise _rpc_error(exc) from exc
        return rpc_domain.StartLiveResponse(
            call_id=call.call_id, answer_sdp=call.answer_sdp
        )

    async def handle_look_at_screen(
        self, request: rpc_domain.LookAtScreenRequest
    ) -> rpc_domain.LookAtScreenResponse:
        look = domain.Look(
            jpeg=request.jpeg,
            question=request.question,
            agent_name=request.agent_name or domain.DEFAULT_AGENT_NAME,
        )
        try:
            text = await self._live.look(look)
        except domain.LiveError as exc:
            raise _rpc_error(exc) from exc
        return rpc_domain.LookAtScreenResponse(text)

    async def handle_live_status(
        self, request: rpc_domain.LiveStatusRequest
    ) -> rpc_domain.LiveStatusResponse:
        del request
        try:
            status = await self._live.status()
        except domain.LiveError as exc:
            raise _rpc_error(exc) from exc
        return rpc_domain.LiveStatusResponse(
            is_signed_in=status.is_signed_in,
            voices=status.voices,
            default_voice=status.default_voice,
        )

    async def handle_check_telling(
        self, request: rpc_domain.CheckTellingRequest
    ) -> rpc_domain.CheckTellingResponse:
        try:
            is_told = await self._live.was_told(request.telling)
        except domain.LiveError as exc:
            raise _rpc_error(exc) from exc
        return rpc_domain.CheckTellingResponse(is_told)


def _rpc_error(error: domain.LiveError) -> rpc_domain.RpcDomainError:
    match error:
        case domain.NotSignedInError():
            return rpc_domain.LiveNotSignedInError()
        case domain.UsedUpError():
            return rpc_domain.LiveUsedUpError(
                resets_at_ms=error.resets_at_ms, provider_message=error.message
            )
        case domain.RefusedError():
            return rpc_domain.LiveRefusedError(error.message)
        case domain.TooSlowError():
            return rpc_domain.LiveTooSlowError()
        case _:
            return rpc_domain.LiveUnavailableError()
