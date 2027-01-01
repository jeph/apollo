from __future__ import annotations

import asyncio
import functools
import logging
from typing import TYPE_CHECKING, Any, TypeVar

import jsonrpcclient
import jsonrpcserver
import pydantic

from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.rpc import contract, message_codec, upload_buffer, wire_models
from apollo_plugin.rpc import domain as rpc_domain

if TYPE_CHECKING:
    from collections.abc import Awaitable, Callable, Mapping

    JsonRpcMethod = Callable[..., Awaitable[object]]

_LOGGER = logging.getLogger(__name__)

_DEFERRED_METHODS = frozenset(
    {
        contract.BEGIN_PUSH.name,
        contract.CONFIRM_PUSH.name,
        contract.START_LIVE.name,
        contract.START_PILOT.name,
        contract.LIVE_STATUS.name,
        contract.CHECK_TELLING.name,
    }
)

_ParamsT = TypeVar("_ParamsT", bound=wire_models.ApolloWireModel)
_ResultT = TypeVar("_ResultT", bound=wire_models.ApolloWireModel)
_DomainReqT = TypeVar("_DomainReqT")


def _parse_error_payload(details: str) -> bytes:
    return message_codec.encode(
        {
            "jsonrpc": "2.0",
            "error": {
                "code": -32700,
                "message": "Parse error",
                "data": details,
            },
            "id": None,
        }
    )


_ERROR_SPECS: tuple[
    tuple[type[rpc_domain.RpcDomainError], int, str, str],
    ...,
] = (
    (
        rpc_domain.UnsupportedProtocolVersionError,
        -32001,
        "Unsupported protocol version",
        "unsupported_protocol_version",
    ),
    (
        rpc_domain.PairingUnavailableError,
        -32002,
        "Pairing unavailable",
        "pairing_unavailable",
    ),
    (rpc_domain.UnauthorizedError, -32003, "Unauthorized", "unauthorized"),
    (
        rpc_domain.GatewayUnavailableError,
        -32004,
        "Gateway unavailable",
        "gateway_unavailable",
    ),
    (rpc_domain.NotFoundError, -32005, "Not found", "not_found"),
    (rpc_domain.ConflictError, -32006, "Conflict", "conflict"),
    (
        rpc_domain.LiveNotSignedInError,
        -32007,
        "Not signed in to ChatGPT",
        "live_not_signed_in",
    ),
    (rpc_domain.LiveUsedUpError, -32008, "Voice allowance used up", "live_used_up"),
    (rpc_domain.LiveRefusedError, -32009, "Call refused", "live_refused"),
    (rpc_domain.LiveUnavailableError, -32010, "Live unavailable", "live_unavailable"),
    (rpc_domain.LiveTooSlowError, -32011, "ChatGPT took too long", "live_too_slow"),
    (rpc_domain.RpcDomainError, -32602, "Invalid params", "invalid_params"),
)


def error_codes() -> dict[str, int]:
    return {reason: code for _, code, _, reason in _ERROR_SPECS}


def _domain_error_result(
    error: rpc_domain.RpcDomainError,
    *,
    hide_details: bool = False,
) -> object:
    code, message, reason = next(
        (code, message, reason)
        for error_type, code, message, reason in _ERROR_SPECS
        if isinstance(error, error_type)
    )
    data = wire_models.RpcErrorData(
        reason=reason,
        details="Request failed" if hide_details else error.details,
        protocol_version=rpc_domain.PROTOCOL_VERSION
        if isinstance(error, rpc_domain.UnsupportedProtocolVersionError)
        else None,
        resets_at_ms=error.resets_at_ms
        if isinstance(error, rpc_domain.LiveUsedUpError)
        else None,
        provider_message=error.provider_message
        if isinstance(error, rpc_domain.LiveRefusedError)
        else None,
    )
    return jsonrpcserver.Error(code, message, data=data.model_dump(mode="json"))


def _make_typed_method(
    method: contract.Method[_ParamsT, _ResultT],
    handler: Callable[[_ParamsT], Awaitable[_ResultT]],
) -> tuple[str, JsonRpcMethod]:
    params_cls = method.params
    sensitive = params_cls.model_config.get("hide_input_in_errors", False)

    async def _method(**kwargs: object) -> object:
        try:
            params = params_cls.model_validate(kwargs)
        except pydantic.ValidationError as exc:
            details = "Invalid request parameters" if sensitive else str(exc)
            return _domain_error_result(rpc_domain.InvalidParamsError(details))
        try:
            result_model = await handler(params)
        except rpc_domain.RpcDomainError as exc:
            return _domain_error_result(exc, hide_details=sensitive)
        except Exception as exc:
            if not sensitive:
                raise
            message = f"Request failed ({type(exc).__name__})"
            raise RuntimeError(message) from None
        return jsonrpcserver.Success(result_model.model_dump())

    return method.name, _method


def _bind(
    method: contract.Method[_ParamsT, _ResultT],
    to_domain: Callable[[_ParamsT], _DomainReqT],
    handler: rpc_domain.Handler[_DomainReqT, object] | None,
) -> tuple[str, JsonRpcMethod]:
    async def _invoke(params: _ParamsT) -> _ResultT:
        request = to_domain(params)
        response = await rpc_domain.paired(handler)(request)
        if response is None:
            return method.result()
        return wire_models.from_domain(method.result, response)

    return _make_typed_method(method, _invoke)


def _bind_fields(
    method: contract.Method[_ParamsT, _ResultT],
    request: Callable[..., _DomainReqT],
    handler: rpc_domain.Handler[_DomainReqT, object] | None,
) -> tuple[str, JsonRpcMethod]:
    return _bind(method, lambda params: request(**dict(params)), handler)


def build_rpc_methods(
    handlers: rpc_domain.RpcHandlers,
    uploads: upload_buffer.UploadSession | None,
) -> dict[str, JsonRpcMethod]:
    def _require_uploads() -> upload_buffer.UploadSession:
        if uploads is None:
            raise rpc_domain.UnauthorizedError
        return uploads

    async def _upload_offset(
        params: wire_models.UploadOffsetParams,
    ) -> wire_models.UploadOffsetResult:
        offset = await _require_uploads().offset(params.client_message_id)
        return wire_models.UploadOffsetResult(next_offset=offset)

    async def _upload_chunk(
        params: wire_models.UploadChunkParams,
    ) -> wire_models.UploadChunkResult:
        offset = await _require_uploads().append(
            params.client_message_id,
            params.offset,
            params.data,
        )
        return wire_models.UploadChunkResult(next_offset=offset)

    async def _send(params: wire_models.SendParams) -> wire_models.SendResult:
        send = rpc_domain.paired(handlers.send)
        if params.data is not None or not params.attachments:
            files = wire_models.inline_files(params.attachments, params.data or b"")
            response = await send(wire_models.send_params_to_domain(params, files))
            return wire_models.from_domain(wire_models.SendResult, response)
        staged = await _require_uploads().read(
            params.client_message_id, wire_models.staged_files(params.attachments)
        )
        response = await send(wire_models.send_params_to_domain(params, staged))
        await _require_uploads().finish(params.client_message_id)
        return wire_models.from_domain(wire_models.SendResult, response)

    return dict(
        (
            _bind_fields(
                contract.PAIR,
                rpc_domain.PairRequest,
                functools.partial(rpc_domain.pair_device, handlers.pair),
            ),
            _bind_fields(
                contract.BEGIN_PUSH, rpc_domain.BeginPushRequest, handlers.begin_push
            ),
            _bind_fields(
                contract.CONFIRM_PUSH,
                rpc_domain.ConfirmPushRequest,
                handlers.confirm_push,
            ),
            _bind_fields(
                contract.CLEAR_PUSH, rpc_domain.ClearPushRequest, handlers.clear_push
            ),
            _bind_fields(contract.ACK, rpc_domain.AckRequest, handlers.ack),
            _make_typed_method(contract.UPLOAD_OFFSET, _upload_offset),
            _make_typed_method(contract.UPLOAD_CHUNK, _upload_chunk),
            _make_typed_method(contract.SEND, _send),
            _bind_fields(
                contract.GET_ATTACHMENT,
                rpc_domain.GetAttachmentRequest,
                handlers.get_attachment,
            ),
            _bind_fields(
                contract.CANCEL_QUEUED,
                rpc_domain.CancelQueuedRequest,
                handlers.cancel_queued,
            ),
            _bind(
                contract.ADD_SPOKEN_LINES,
                wire_models.add_spoken_lines_params_to_domain,
                handlers.add_spoken_lines,
            ),
            _bind_fields(contract.STOP, rpc_domain.StopRequest, handlers.stop),
            _bind(contract.SYNC, wire_models.sync_params_to_domain, handlers.sync),
            _bind_fields(
                contract.READ_INBOX, rpc_domain.ReadInboxRequest, handlers.read_inbox
            ),
            _bind_fields(
                contract.READ_CONVERSATION,
                rpc_domain.ReadConversationRequest,
                handlers.read_conversation,
            ),
            _bind_fields(contract.RENAME, rpc_domain.RenameRequest, handlers.rename),
            _bind_fields(contract.DELETE, rpc_domain.DeleteRequest, handlers.delete),
            _bind_fields(contract.HISTORY, rpc_domain.HistoryRequest, handlers.history),
            _bind_fields(contract.SEARCH, rpc_domain.SearchRequest, handlers.search),
            _bind(
                contract.RESPOND, wire_models.respond_params_to_domain, handlers.respond
            ),
            _bind_fields(
                contract.COMMANDS, rpc_domain.CommandsRequest, handlers.commands
            ),
            _bind_fields(
                contract.START_LIVE, rpc_domain.StartLiveRequest, handlers.start_live
            ),
            _bind(
                contract.START_PILOT,
                wire_models.start_pilot_params_to_domain,
                handlers.start_pilot,
            ),
            _bind_fields(
                contract.LIVE_STATUS, rpc_domain.LiveStatusRequest, handlers.live_status
            ),
            _bind(
                contract.CHECK_TELLING,
                wire_models.check_telling_params_to_domain,
                handlers.check_telling,
            ),
        )
    )


class JsonRpcNoiseSession:
    def __init__(
        self,
        channel: rpc_domain.EncryptedMessageChannel,
        handlers: rpc_domain.RpcHandlers,
        *,
        event_observer: rpc_domain.SessionEventObserver | None = None,
        uploads: upload_buffer.UploadSession | None = None,
        max_pending_pushes: int = relay_domain.DEFAULT_LIMITS.max_pending_pushes,
    ) -> None:
        self._max_pending_pushes = max_pending_pushes
        self._channel = channel
        self._handlers = handlers
        self._event_observer = event_observer
        self._methods = build_rpc_methods(handlers, uploads)
        self._methods |= (
            _make_typed_method(contract.HELLO, self._hello),
            _make_typed_method(contract.SHARE_SCREEN, self._share_screen),
            _make_typed_method(
                contract.REPORT_ANDROID_ACTION, self._report_android_action
            ),
        )
        self._send_lock = asyncio.Lock()
        self._event_lock = asyncio.Lock()
        self._deferred: dict[asyncio.Task[None], str] = {}
        self._pending_registration = False
        self._registered_observer: rpc_domain.SessionEventObserver | None = None
        self._sync_from: wire_models.SyncPositionWire | None = None
        if event_observer is not None:
            name, handler = _make_typed_method(contract.VISIBILITY, self._visibility)
            self._methods[name] = handler

    async def _hello(self, params: wire_models.HelloParams) -> wire_models.HelloResult:
        rpc_domain.require_supported_version(
            rpc_domain.HelloRequest(params.protocol_version)
        )
        if self._registered_observer is None:
            self._pending_registration = True
            self._sync_from = params.sync_from
        return wire_models.HelloResult()

    async def _visibility(
        self, params: wire_models.VisibilityParams
    ) -> wire_models.VisibilityResult:
        if self._registered_observer is None:
            message = "Session is not registered"
            raise rpc_domain.UnauthorizedError(message)
        await self._registered_observer.set_visibility(self, params.to_domain())
        return wire_models.VisibilityResult()

    async def _share_screen(
        self, params: wire_models.ShareScreenParams
    ) -> wire_models.ShareScreenResult:
        request = wire_models.share_screen_params_to_domain(params)
        await rpc_domain.paired(self._handlers.share_screen)(self, request)
        return wire_models.ShareScreenResult()

    async def _report_android_action(
        self, params: wire_models.ReportAndroidActionParams
    ) -> wire_models.ReportAndroidActionResult:
        request = wire_models.report_android_action_params_to_domain(params)
        await rpc_domain.paired(self._handlers.report_android_action)(self, request)
        return wire_models.ReportAndroidActionResult()

    async def handle_raw_message(
        self, raw_message: bytes, *, can_defer: bool = False
    ) -> bytes | None:
        try:
            request = message_codec.decode(raw_message)
        except (ValueError, RecursionError):
            return _parse_error_payload("Invalid JSON")

        if can_defer and self._can_defer(request):
            task = asyncio.create_task(self._reply_later(request))
            self._deferred[task] = request["method"]
            task.add_done_callback(self._reply_done)
            await asyncio.sleep(0)
            return None
        return await self._dispatch(request)

    def _can_defer(self, request: Mapping[str, object]) -> bool:
        method = request.get("method")
        running = list(self._deferred.values()).count(str(method))
        return method in _DEFERRED_METHODS and running < self._max_pending_pushes

    async def _reply_later(self, request: dict[str, Any]) -> None:
        reply = await self._dispatch(request)
        if reply is not None:
            await self._send_bytes(reply)

    def _reply_done(self, task: asyncio.Task[None]) -> None:
        del self._deferred[task]
        if not task.cancelled() and (error := task.exception()) is not None:
            _LOGGER.warning("Deferred response failed: %s", type(error).__name__)

    async def _dispatch(self, request: dict[str, Any]) -> bytes | None:
        response = await jsonrpcserver.async_dispatch_to_serializable(
            "",
            methods=self._methods,
            deserializer=lambda _: request,
        )
        return message_codec.encode(response) if isinstance(response, dict) else None

    async def send_event(
        self,
        method: str,
        params: Mapping[str, object],
    ) -> None:
        async with self._event_lock:
            await self._notify(method, params)

    async def _notify(self, method: str, params: Mapping[str, object]) -> None:
        notification = jsonrpcclient.notification(method, params=dict(params))
        await self._send_bytes(message_codec.encode(notification))

    async def _register(self, observer: rpc_domain.SessionEventObserver) -> None:
        self._pending_registration = False
        self._registered_observer = observer
        await observer.register(self)
        if self._sync_from is None:
            return
        # An event sent before the answer could be newer than the answer, and
        # the app would then replace it with the older state.
        async with self._event_lock:
            result = await self._sync_result(self._sync_from)
            await self._notify(
                rpc_domain.EVENT_SYNCED,
                wire_models.SyncedEventParams(result=result).model_dump(mode="json"),
            )

    async def _sync_result(
        self, position: wire_models.SyncPositionWire
    ) -> wire_models.SyncResult | None:
        try:
            response = await rpc_domain.paired(self._handlers.sync)(
                rpc_domain.SyncRequest(
                    inbox_revision=position.inbox_revision,
                    conversation_cursor=position.conversation_cursor,
                )
            )
            return wire_models.from_domain(wire_models.SyncResult, response)
        except Exception:
            _LOGGER.exception("could not sync along with the handshake")
            return None

    async def serve(self) -> None:
        try:
            await self._serve_until_closed()
        finally:
            if self._event_observer is not None:
                self._event_observer.unregister(self)

    async def _serve_until_closed(self) -> None:
        try:
            await self._serve_requests()
        finally:
            for task in self._deferred:
                task.cancel()
            await asyncio.gather(*self._deferred, return_exceptions=True)

    async def _serve_requests(self) -> None:
        while True:
            try:
                raw_message = await self._channel.recv_message()
            except noise_domain.NoiseSessionError as exc:
                _LOGGER.warning("closing Noise RPC session on error: %s", exc)
                break
            if raw_message is None:
                break
            reply = await self.handle_raw_message(raw_message, can_defer=True)
            if reply is not None:
                await self._send_bytes(reply)
            if self._pending_registration and self._event_observer is not None:
                await self._register(self._event_observer)

    async def _send_bytes(self, payload: bytes) -> None:
        async with self._send_lock:
            await self._channel.send_message(payload)
