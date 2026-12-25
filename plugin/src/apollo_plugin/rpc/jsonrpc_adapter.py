from __future__ import annotations

import asyncio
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

JSONRPC_PARSE_ERROR_CODE = -32700
JSONRPC_METHOD_NOT_FOUND_CODE = -32601
JSONRPC_INVALID_PARAMS_CODE = -32602
ERROR_CODE_UNSUPPORTED_PROTOCOL_VERSION = -32001
ERROR_CODE_PAIRING_UNAVAILABLE = -32002
ERROR_CODE_UNAUTHORIZED = -32003
ERROR_CODE_GATEWAY_UNAVAILABLE = -32004
ERROR_CODE_NOT_FOUND = -32005
ERROR_CODE_CONFLICT = -32006
ERROR_CODE_LIVE_NOT_SIGNED_IN = -32007
ERROR_CODE_LIVE_USED_UP = -32008
ERROR_CODE_LIVE_REFUSED = -32009
ERROR_CODE_LIVE_UNAVAILABLE = -32010
ERROR_CODE_LIVE_TOO_SLOW = -32011

_DEFERRED_METHODS = frozenset(
    {
        rpc_domain.METHOD_BEGIN_PUSH,
        rpc_domain.METHOD_CONFIRM_PUSH,
        rpc_domain.METHOD_START_LIVE,
        rpc_domain.METHOD_LOOK_AT_SCREEN,
        rpc_domain.METHOD_LIVE_STATUS,
        rpc_domain.METHOD_CHECK_TELLING,
    }
)

_ParamsT = TypeVar("_ParamsT", bound=wire_models.ApolloWireModel)
_ResultT = TypeVar("_ResultT", bound=wire_models.ApolloWireModel)
_DomainReqT = TypeVar("_DomainReqT")
_DomainRespT = TypeVar("_DomainRespT")

# Indirect through Any so ty avoids oslash.Either recursion in jsonrpcserver 5.2.
_RPC_SERVER_MODULE: Any = jsonrpcserver


def _success_result(result: object) -> object:
    return _RPC_SERVER_MODULE.Success(result)


def _error_result(code: int, message: str, *, data: object) -> object:
    return _RPC_SERVER_MODULE.Error(code, message, data=data)


def _parse_error_payload(details: str) -> bytes:
    return message_codec.encode(
        {
            "jsonrpc": "2.0",
            "error": {
                "code": JSONRPC_PARSE_ERROR_CODE,
                "message": "Parse error",
                "data": details,
            },
            "id": None,
        }
    )


_SIMPLE_ERROR_SPECS: tuple[
    tuple[type[rpc_domain.RpcDomainError], int, str, str],
    ...,
] = (
    (
        rpc_domain.PairingUnavailableError,
        ERROR_CODE_PAIRING_UNAVAILABLE,
        "Pairing unavailable",
        wire_models.REASON_PAIRING_UNAVAILABLE,
    ),
    (
        rpc_domain.UnauthorizedError,
        ERROR_CODE_UNAUTHORIZED,
        "Unauthorized",
        wire_models.REASON_UNAUTHORIZED,
    ),
    (
        rpc_domain.GatewayUnavailableError,
        ERROR_CODE_GATEWAY_UNAVAILABLE,
        "Gateway unavailable",
        wire_models.REASON_GATEWAY_UNAVAILABLE,
    ),
    (
        rpc_domain.NotFoundError,
        ERROR_CODE_NOT_FOUND,
        "Not found",
        wire_models.REASON_NOT_FOUND,
    ),
    (
        rpc_domain.ConflictError,
        ERROR_CODE_CONFLICT,
        "Conflict",
        wire_models.REASON_CONFLICT,
    ),
    (
        rpc_domain.LiveNotSignedInError,
        ERROR_CODE_LIVE_NOT_SIGNED_IN,
        "Not signed in to ChatGPT",
        wire_models.REASON_LIVE_NOT_SIGNED_IN,
    ),
    (
        rpc_domain.LiveUnavailableError,
        ERROR_CODE_LIVE_UNAVAILABLE,
        "Live unavailable",
        wire_models.REASON_LIVE_UNAVAILABLE,
    ),
    (
        rpc_domain.LiveTooSlowError,
        ERROR_CODE_LIVE_TOO_SLOW,
        "ChatGPT took too long",
        wire_models.REASON_LIVE_TOO_SLOW,
    ),
)


def error_codes() -> dict[str, int]:
    return {
        wire_models.REASON_UNSUPPORTED_PROTOCOL_VERSION: (
            ERROR_CODE_UNSUPPORTED_PROTOCOL_VERSION
        ),
        wire_models.REASON_INVALID_PARAMS: JSONRPC_INVALID_PARAMS_CODE,
        wire_models.REASON_LIVE_USED_UP: ERROR_CODE_LIVE_USED_UP,
        wire_models.REASON_LIVE_REFUSED: ERROR_CODE_LIVE_REFUSED,
        **{reason: code for _, code, _, reason in _SIMPLE_ERROR_SPECS},
    }


def _domain_error_result(
    error: rpc_domain.RpcDomainError,
    *,
    hide_details: bool = False,
) -> object:
    details = "Request failed" if hide_details else error.details
    if isinstance(error, rpc_domain.UnsupportedProtocolVersionError):
        data = wire_models.RpcErrorData(
            reason=wire_models.REASON_UNSUPPORTED_PROTOCOL_VERSION,
            details=details,
            min_protocol_version=rpc_domain.PROTOCOL_VERSION,
            max_protocol_version=rpc_domain.PROTOCOL_VERSION,
        )
        return _error_result(
            ERROR_CODE_UNSUPPORTED_PROTOCOL_VERSION,
            "Unsupported protocol version",
            data=data.model_dump(mode="json"),
        )
    if isinstance(error, rpc_domain.LiveUsedUpError):
        data = wire_models.RpcErrorData(
            reason=wire_models.REASON_LIVE_USED_UP,
            details=details,
            resets_at_ms=error.resets_at_ms,
            provider_message=error.provider_message,
        )
        return _error_result(
            ERROR_CODE_LIVE_USED_UP,
            "Voice allowance used up",
            data=data.model_dump(mode="json"),
        )
    if isinstance(error, rpc_domain.LiveRefusedError):
        data = wire_models.RpcErrorData(
            reason=wire_models.REASON_LIVE_REFUSED,
            details=details,
            provider_message=error.provider_message,
        )
        return _error_result(
            ERROR_CODE_LIVE_REFUSED,
            "Call refused",
            data=data.model_dump(mode="json"),
        )
    for error_type, code, message, reason in _SIMPLE_ERROR_SPECS:
        if isinstance(error, error_type):
            data = wire_models.RpcErrorData(reason=reason, details=details)
            return _error_result(code, message, data=data.model_dump(mode="json"))

    data = wire_models.RpcErrorData(
        reason=wire_models.REASON_INVALID_PARAMS,
        details=details,
    )
    return _error_result(
        JSONRPC_INVALID_PARAMS_CODE,
        "Invalid params",
        data=data.model_dump(mode="json"),
    )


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
        return _success_result(result_model.model_dump())

    return method.name, _method


def _bind_async_method(
    method: contract.Method[_ParamsT, _ResultT],
    to_domain: Callable[[_ParamsT], _DomainReqT],
    handler: Callable[[_DomainReqT], Awaitable[_DomainRespT]],
    from_domain: Callable[[_DomainRespT], _ResultT],
) -> tuple[str, JsonRpcMethod]:
    async def _invoke(params: _ParamsT) -> _ResultT:
        response = await handler(to_domain(params))
        return from_domain(response)

    return _make_typed_method(method, _invoke)


def build_rpc_methods(
    service: rpc_domain.CoreRpcService,
    uploads: upload_buffer.UploadSession | None,
    *,
    on_hello: Callable[[wire_models.HelloParams], None] | None = None,
) -> dict[str, JsonRpcMethod]:
    async def _hello(params: wire_models.HelloParams) -> wire_models.HelloResult:
        response = service.handle_hello(wire_models.hello_params_to_domain(params))
        if on_hello is not None:
            on_hello(params)
        return wire_models.hello_result_from_domain(response)

    def _require_uploads() -> upload_buffer.UploadSession:
        service.require_send_handler()
        if uploads is None:
            message = "Uploads need a paired device"
            raise rpc_domain.UnauthorizedError(message)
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
        handler = service.require_send_handler()
        if params.data is not None or not params.attachments:
            files = wire_models.inline_files(params.attachments, params.data or b"")
            request = wire_models.send_params_to_domain(params, files)
            return wire_models.send_result_from_domain(
                await handler.handle_send(request)
            )
        staged = await _require_uploads().read(
            params.client_message_id, wire_models.staged_files(params.attachments)
        )
        request = wire_models.send_params_to_domain(params, staged)
        response = await handler.handle_send(request)
        await _require_uploads().finish(params.client_message_id)
        return wire_models.send_result_from_domain(response)

    return dict(
        (
            _make_typed_method(contract.HELLO, _hello),
            _bind_async_method(
                contract.PAIR,
                wire_models.pair_params_to_domain,
                service.handle_pair,
                wire_models.pair_result_from_domain,
            ),
            _bind_async_method(
                contract.BEGIN_PUSH,
                wire_models.begin_push_params_to_domain,
                service.handle_begin_push,
                wire_models.begin_push_result_from_domain,
            ),
            _bind_async_method(
                contract.CONFIRM_PUSH,
                wire_models.confirm_push_params_to_domain,
                service.handle_confirm_push,
                wire_models.confirm_push_result_from_domain,
            ),
            _bind_async_method(
                contract.CLEAR_PUSH,
                wire_models.clear_push_params_to_domain,
                service.handle_clear_push,
                wire_models.clear_push_result_from_domain,
            ),
            _bind_async_method(
                contract.ACK,
                wire_models.ack_params_to_domain,
                service.handle_ack,
                wire_models.ack_result_from_domain,
            ),
            _make_typed_method(contract.UPLOAD_OFFSET, _upload_offset),
            _make_typed_method(contract.UPLOAD_CHUNK, _upload_chunk),
            _make_typed_method(contract.SEND, _send),
            _bind_async_method(
                contract.GET_ATTACHMENT,
                wire_models.get_attachment_params_to_domain,
                service.handle_get_attachment,
                wire_models.get_attachment_result_from_domain,
            ),
            _bind_async_method(
                contract.CANCEL_QUEUED,
                wire_models.cancel_queued_params_to_domain,
                service.handle_cancel_queued,
                wire_models.cancel_queued_result_from_domain,
            ),
            _bind_async_method(
                contract.ADD_SPOKEN_LINES,
                wire_models.add_spoken_lines_params_to_domain,
                service.handle_add_spoken_lines,
                wire_models.add_spoken_lines_result_from_domain,
            ),
            _bind_async_method(
                contract.STOP,
                wire_models.stop_params_to_domain,
                service.handle_stop,
                wire_models.stop_result_from_domain,
            ),
            _bind_async_method(
                contract.SYNC,
                wire_models.sync_params_to_domain,
                service.handle_sync,
                wire_models.sync_result_from_domain,
            ),
            _bind_async_method(
                contract.READ_INBOX,
                wire_models.read_inbox_params_to_domain,
                service.handle_read_inbox,
                wire_models.read_inbox_result_from_domain,
            ),
            _bind_async_method(
                contract.READ_CONVERSATION,
                wire_models.read_conversation_params_to_domain,
                service.handle_read_conversation,
                wire_models.read_conversation_result_from_domain,
            ),
            _bind_async_method(
                contract.RENAME,
                wire_models.rename_params_to_domain,
                service.handle_rename,
                wire_models.rename_result_from_domain,
            ),
            _bind_async_method(
                contract.DELETE,
                wire_models.delete_params_to_domain,
                service.handle_delete,
                wire_models.delete_result_from_domain,
            ),
            _bind_async_method(
                contract.HISTORY,
                wire_models.history_params_to_domain,
                service.handle_history,
                wire_models.history_result_from_domain,
            ),
            _bind_async_method(
                contract.SEARCH,
                wire_models.search_params_to_domain,
                service.handle_search,
                wire_models.search_result_from_domain,
            ),
            _bind_async_method(
                contract.RESPOND,
                wire_models.respond_params_to_domain,
                service.handle_respond,
                wire_models.respond_result_from_domain,
            ),
            _bind_async_method(
                contract.COMMANDS,
                wire_models.commands_params_to_domain,
                service.handle_commands,
                wire_models.commands_result_from_domain,
            ),
            _bind_async_method(
                contract.START_LIVE,
                wire_models.start_live_params_to_domain,
                service.handle_start_live,
                wire_models.start_live_result_from_domain,
            ),
            _bind_async_method(
                contract.LOOK_AT_SCREEN,
                wire_models.look_at_screen_params_to_domain,
                service.handle_look_at_screen,
                wire_models.look_at_screen_result_from_domain,
            ),
            _bind_async_method(
                contract.LIVE_STATUS,
                wire_models.live_status_params_to_domain,
                service.handle_live_status,
                wire_models.live_status_result_from_domain,
            ),
            _bind_async_method(
                contract.CHECK_TELLING,
                wire_models.check_telling_params_to_domain,
                service.handle_check_telling,
                wire_models.check_telling_result_from_domain,
            ),
        )
    )


class JsonRpcNoiseSession:
    def __init__(
        self,
        channel: rpc_domain.EncryptedMessageChannel,
        service: rpc_domain.CoreRpcService,
        *,
        event_observer: rpc_domain.SessionEventObserver | None = None,
        uploads: upload_buffer.UploadSession | None = None,
        max_pending_pushes: int = relay_domain.DEFAULT_LIMITS.max_pending_pushes,
    ) -> None:
        self._max_pending_pushes = max_pending_pushes
        self._channel = channel
        self._service = service
        self._event_observer = event_observer
        self._methods = build_rpc_methods(
            service,
            uploads,
            on_hello=self._on_hello if event_observer is not None else None,
        )
        name, handler = _make_typed_method(contract.SHARE_SCREEN, self._share_screen)
        self._methods[name] = handler
        name, handler = _make_typed_method(
            contract.REPORT_PHONE_ACTION, self._report_phone_action
        )
        self._methods[name] = handler
        self._send_lock = asyncio.Lock()
        self._event_lock = asyncio.Lock()
        self._deferred: dict[asyncio.Task[None], str] = {}
        self._pending_registration = False
        self._registered = False
        self._sync_from: wire_models.SyncPositionWire | None = None
        if event_observer is not None:
            name, handler = _make_typed_method(contract.VISIBILITY, self._visibility)
            self._methods[name] = handler

    def _on_hello(self, params: wire_models.HelloParams) -> None:
        if self._registered:
            return
        self._pending_registration = True
        self._sync_from = params.sync_from

    async def _visibility(
        self, params: wire_models.VisibilityParams
    ) -> wire_models.VisibilityResult:
        if not self._registered or self._event_observer is None:
            message = "Session is not registered"
            raise rpc_domain.UnauthorizedError(message)
        await self._event_observer.set_visibility(self, params.to_domain())
        return wire_models.VisibilityResult()

    async def _share_screen(
        self, params: wire_models.ShareScreenParams
    ) -> wire_models.ShareScreenResult:
        response = await self._service.handle_share_screen(
            self, wire_models.share_screen_params_to_domain(params)
        )
        return wire_models.ShareScreenResult(accepted=response.accepted)

    async def _report_phone_action(
        self, params: wire_models.ReportPhoneActionParams
    ) -> wire_models.ReportPhoneActionResult:
        response = await self._service.handle_report_phone_action(
            self, wire_models.report_phone_action_params_to_domain(params)
        )
        return wire_models.ReportPhoneActionResult(accepted=response.accepted)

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
        self._registered = True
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
            response = await self._service.handle_sync(
                wire_models.sync_position_to_domain(position)
            )
            return wire_models.sync_result_from_domain(response)
        except Exception:
            _LOGGER.exception("could not sync along with the handshake")
            return None

    async def serve(self) -> None:
        try:
            await self._serve_requests()
        finally:
            for task in self._deferred:
                task.cancel()
            if self._deferred:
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


class JsonRpcNoiseServer:
    def __init__(
        self,
        service: rpc_domain.CoreRpcService,
        *,
        event_observer: rpc_domain.SessionEventObserver | None = None,
        uploads: upload_buffer.UploadSession | None = None,
        max_pending_pushes: int = relay_domain.DEFAULT_LIMITS.max_pending_pushes,
    ) -> None:
        self._max_pending_pushes = max_pending_pushes
        self._service = service
        self._uploads = uploads
        self._event_observer = event_observer

    async def serve_channel(
        self,
        channel: rpc_domain.EncryptedMessageChannel,
    ) -> None:
        session = JsonRpcNoiseSession(
            channel,
            self._service,
            event_observer=self._event_observer,
            uploads=self._uploads,
            max_pending_pushes=self._max_pending_pushes,
        )
        try:
            await session.serve()
        finally:
            if self._event_observer is not None:
                self._event_observer.unregister(session)
