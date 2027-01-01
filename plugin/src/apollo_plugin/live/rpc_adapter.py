from __future__ import annotations

from apollo_plugin.live import domain, earlier_chat
from apollo_plugin.rpc import domain as rpc_domain


class LiveRpcAdapter:
    def __init__(
        self, live: domain.LiveService, chats: earlier_chat.ChatReader
    ) -> None:
        self._live = live
        self._chats = chats

    async def handle_start_live(
        self, request: rpc_domain.StartLiveRequest
    ) -> rpc_domain.StartLiveResponse:
        offer = domain.Offer(
            sdp=request.offer_sdp,
            voice=request.voice,
            language=request.language,
            time_zone=request.time_zone,
            agent_name=request.agent_name,
            earlier=await self._read_earlier(request.conversation_id),
        )
        try:
            call = await self._live.start(offer)
        except domain.LiveError as exc:
            raise _rpc_error(exc) from exc
        return rpc_domain.StartLiveResponse(call.answer_sdp)

    async def handle_start_pilot(
        self, request: rpc_domain.StartPilotRequest
    ) -> rpc_domain.StartPilotResponse:
        offer = domain.PilotOffer(
            sdp=request.offer_sdp,
            platform=request.platform,
            width=request.width,
            height=request.height,
            language=request.language,
            time_zone=request.time_zone,
            agent_name=request.agent_name,
            earlier=await self._read_earlier(request.conversation_id),
        )
        try:
            call = await self._live.start_pilot(offer)
        except domain.LiveError as exc:
            raise _rpc_error(exc) from exc
        return rpc_domain.StartPilotResponse(call.answer_sdp)

    async def _read_earlier(
        self, conversation_id: str | None
    ) -> earlier_chat.EarlierChat:
        if conversation_id is None:
            return earlier_chat.NO_CHAT
        return await self._chats.read_latest(conversation_id)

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
            return rpc_domain.LiveUsedUpError(resets_at_ms=error.resets_at_ms)
        case domain.RefusedError():
            return rpc_domain.LiveRefusedError(error.message)
        case domain.TooSlowError():
            return rpc_domain.LiveTooSlowError()
        case _:
            return rpc_domain.LiveUnavailableError()
