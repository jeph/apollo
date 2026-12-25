from __future__ import annotations

import asyncio
import base64
import contextlib
import datetime as dt
import json
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable

import jsonrpcclient
import pydantic
import pytest

from apollo_plugin.credentials import crypto_adapter
from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.live import call_context as live_context
from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.noise import noiseprotocol_adapter
from apollo_plugin.pairing import domain as pairing_domain
from apollo_plugin.pairing import file_store as pairing_file_store
from apollo_plugin.phone import domain as phone_domain
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import (
    jsonrpc_adapter,
    message_codec,
    schema_export,
    session_handler,
    wire_models,
)
from apollo_plugin.screen import domain as screen_domain

_JPEG = b"\xff\xd8\xffpicture"
_PUSH_FID = "c1234567890123456789-_"
_PUSH_REQUEST = "r" * 42 + "A"
_SPOKEN = [
    {"speaker": "user", "text": "Text Ana."},
    {"speaker": "voice", "text": "That you're late?"},
]
_TURNS = (
    live_context.SpokenTurn(live_context.Speaker.USER, "Text Ana."),
    live_context.SpokenTurn(live_context.Speaker.VOICE, "That you're late?"),
)
_CHALLENGE = "x" * 42 + "8"
_BEGIN = {"fid": _PUSH_FID, "request_id": _PUSH_REQUEST}
_CONFIRM = {**_BEGIN, "challenge": _CHALLENGE}


class _MemoryDataChannel:
    def __init__(
        self,
        inbound: asyncio.Queue[bytes | None],
        outbound: asyncio.Queue[bytes | None],
    ) -> None:
        self._inbound = inbound
        self._outbound = outbound
        self.closed = False

    async def recv_bytes(self) -> bytes | None:
        return await self._inbound.get()

    async def send_bytes(self, payload: bytes) -> None:
        await self._outbound.put(payload)

    async def close(self) -> None:
        if not self.closed:
            self.closed = True
            await self._outbound.put(None)


def _make_channel_pair() -> tuple[_MemoryDataChannel, _MemoryDataChannel]:
    a_to_b: asyncio.Queue[bytes | None] = asyncio.Queue()
    b_to_a: asyncio.Queue[bytes | None] = asyncio.Queue()
    return (
        _MemoryDataChannel(inbound=b_to_a, outbound=a_to_b),
        _MemoryDataChannel(inbound=a_to_b, outbound=b_to_a),
    )


class _StubPairHandler:
    def __init__(self, response: rpc_domain.PairResponse) -> None:
        self._response = response
        self.received_names: list[str] = []

    async def handle_pair(
        self,
        request: rpc_domain.PairRequest,
    ) -> rpc_domain.PairResponse:
        self.received_names.append(request.device_name)
        return self._response


class _ReadInboxHandler:
    def __init__(self) -> None:
        self.through_id: int | None = None

    async def handle_read_inbox(
        self,
        request: rpc_domain.ReadInboxRequest,
    ) -> rpc_domain.ReadInboxResponse:
        self.through_id = request.through_id
        return rpc_domain.ReadInboxResponse(through_id=request.through_id)


class _ReportPhoneActionHandler:
    def __init__(self) -> None:
        self.reports: list[
            tuple[rpc_domain.EventSender, rpc_domain.ReportPhoneActionRequest]
        ] = []

    async def handle_report_phone_action(
        self,
        session: rpc_domain.EventSender,
        request: rpc_domain.ReportPhoneActionRequest,
    ) -> rpc_domain.ReportPhoneActionResponse:
        self.reports.append((session, request))
        return rpc_domain.ReportPhoneActionResponse(accepted=True)


class _CatchUp:
    async def register(self, sender: rpc_domain.EventSender) -> None:
        await sender.send_event("turn", {"conversation_id": "trip"})

    async def set_visibility(
        self, sender: rpc_domain.EventSender, visibility: rpc_domain.SessionVisibility
    ) -> None:
        pass

    def unregister(self, sender: rpc_domain.EventSender) -> None:
        pass


class _SyncHandler:
    def __init__(self, response: rpc_domain.SyncResponse | None) -> None:
        self._response = response
        self.requests: list[rpc_domain.SyncRequest] = []

    async def handle_sync(
        self, request: rpc_domain.SyncRequest
    ) -> rpc_domain.SyncResponse:
        self.requests.append(request)
        if self._response is None:
            msg = "disk full"
            raise OSError(msg)
        return self._response


class _PushHandler:
    def __init__(self) -> None:
        self.request: object | None = None
        self.pending = {"e" * 128}

    async def handle_begin_push(
        self, request: rpc_domain.BeginPushRequest
    ) -> rpc_domain.BeginPushResponse:
        self.request = request
        return rpc_domain.BeginPushResponse(authorized=False)

    async def handle_confirm_push(
        self, request: rpc_domain.ConfirmPushRequest
    ) -> rpc_domain.ConfirmPushResponse:
        self.request = request
        return rpc_domain.ConfirmPushResponse()

    async def handle_clear_push(
        self, request: rpc_domain.ClearPushRequest
    ) -> rpc_domain.ClearPushResponse:
        self.request = request
        return rpc_domain.ClearPushResponse()

    async def handle_ack(
        self,
        request: rpc_domain.AckRequest,
    ) -> rpc_domain.AckResponse:
        if request.event_id not in self.pending:
            return rpc_domain.AckResponse(ok=False)
        self.pending.remove(request.event_id)
        return rpc_domain.AckResponse(ok=True)


class _InMemorySecretsRepo:
    def __init__(self, bundle: credentials_domain.SecretsBundle) -> None:
        self._bundle: credentials_domain.SecretsBundle | None = bundle

    def load(self) -> credentials_domain.SecretsBundle | None:
        return self._bundle

    def save(self, bundle: credentials_domain.SecretsBundle) -> None:
        self._bundle = bundle


async def _open_noise_pair(
    *,
    psk: bytes | None = None,
) -> tuple[
    noise_domain.NoiseEncryptedChannel,
    noise_domain.NoiseEncryptedChannel,
]:
    keypair = crypto_adapter.X25519KeyPairGenerator().generate()
    resolved_psk = psk if psk is not None else bytes([0x42] * 32)
    factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()
    init_transport, resp_transport = _make_channel_pair()

    init_cipher = factory.create(
        noise_domain.NoiseHandshakeConfig(
            role=noise_domain.NoiseRole.INITIATOR,
            psk=resolved_psk,
            remote_static_public_key=keypair.public_key,
        ),
    )
    resp_cipher = factory.create(
        noise_domain.NoiseHandshakeConfig(
            role=noise_domain.NoiseRole.RESPONDER,
            psk=resolved_psk,
            local_static_private_key=keypair.private_key,
        ),
    )
    (init_ch, _), resp_ch = await asyncio.gather(
        noise_domain.perform_initiator_handshake(init_transport, init_cipher),
        noise_domain.perform_responder_handshake(resp_transport, resp_cipher),
    )
    return init_ch, resp_ch


async def _send_rpc(
    channel: noise_domain.NoiseEncryptedChannel,
    method: str,
    params: dict[str, Any],
    request_id: int = 1,
) -> dict[str, Any]:
    raw_req = jsonrpcclient.request_json(method, params=params, id=request_id)
    await channel.send_message(raw_req.encode("utf-8"))
    raw_resp = await channel.recv_message()
    assert raw_resp is not None
    parsed: dict[str, Any] = json.loads(raw_resp.decode("utf-8"))
    return parsed


async def _receive(channel: noise_domain.NoiseEncryptedChannel) -> dict[str, Any]:
    raw = await channel.recv_message()
    assert raw is not None
    return message_codec.decode(raw)


async def _push_rpc(
    handler: rpc_domain.PushHandler | None,
    method: str,
    params: dict[str, Any],
) -> dict[str, Any]:
    init_ch, resp_ch = await _open_noise_pair()
    service = rpc_domain.CoreRpcService(
        plugin_version="0.1.0",
        handlers=rpc_domain.RpcHandlers(push_handler=handler),
    )
    server = jsonrpc_adapter.JsonRpcNoiseSession(
        resp_ch,
        service,
    )
    server_task = asyncio.create_task(server.serve())
    try:
        return await _send_rpc(init_ch, method, params)
    finally:
        await init_ch.close()
        await server_task


class _NoPairing:
    def active_challenge(self) -> None: ...


def _make_session_handler(
    *,
    secrets_service: credentials_domain.SecretsService,
    pairing_challenge_provider: rpc_domain.PairingChallengeProvider | None = None,
    send_handler_factory: (
        Callable[[rpc_domain.AuthenticatedDevice], rpc_domain.SendHandler] | None
    ) = None,
    event_observer: rpc_domain.SessionEventObserver | None = None,
    limits: relay_domain.RelayLimits = relay_domain.DEFAULT_LIMITS,
) -> session_handler.NoiseRpcSessionHandler:
    def _build_rpc_server(
        context: rpc_domain.RpcSessionContext,
    ) -> rpc_domain.RpcSessionServer:
        send_handler: rpc_domain.SendHandler | None = None
        observer: rpc_domain.SessionEventObserver | None = None
        if context.authenticated_device is not None:
            if callable(send_handler_factory):
                send_handler = send_handler_factory(context.authenticated_device)
            observer = event_observer

        rpc_service = rpc_domain.CoreRpcService(
            plugin_version="0.1.0",
            handlers=rpc_domain.RpcHandlers(
                pair_handler=context.pair_handler,
                send_handler=send_handler,
            ),
        )
        return jsonrpc_adapter.JsonRpcNoiseServer(
            rpc_service,
            event_observer=observer,
        )

    return session_handler.NoiseRpcSessionHandler(
        secrets_provider=secrets_service,
        cipher_factory=noiseprotocol_adapter.NoiseProtocolCipherFactory(),
        rpc_server_factory=_build_rpc_server,
        pairing_challenge_provider=(
            pairing_challenge_provider
            if pairing_challenge_provider is not None
            else _NoPairing()
        ),
        on_device_revoked=lambda _device_id: None,
        limits=limits,
    )


def _admitted(
    handler: session_handler.NoiseRpcSessionHandler,
    signal: relay_domain.AppConnectSignal,
) -> relay_domain.DataSession:
    session = handler.admit(signal)
    assert session is not None
    return session


class TestCoreRpcService:
    def test_should_return_plugin_info_for_the_supported_protocol(self) -> None:
        service = rpc_domain.CoreRpcService(plugin_version="0.1.0")

        actual = service.handle_hello(
            rpc_domain.HelloRequest(protocol_version=rpc_domain.PROTOCOL_VERSION)
        )

        assert actual == rpc_domain.HelloResponse(
            protocol_version=rpc_domain.PROTOCOL_VERSION,
            plugin_version="0.1.0",
        )

    @pytest.mark.parametrize(
        "version", [rpc_domain.PROTOCOL_VERSION - 1, rpc_domain.PROTOCOL_VERSION + 1]
    )
    def test_should_reject_older_and_newer_protocols(self, version: int) -> None:
        service = rpc_domain.CoreRpcService(plugin_version="0.1.0")

        with pytest.raises(rpc_domain.UnsupportedProtocolVersionError) as exc_info:
            service.handle_hello(rpc_domain.HelloRequest(protocol_version=version))

        assert exc_info.value.requested_version == version

    def test_should_reject_pair_when_no_pair_handler_is_configured(self) -> None:
        service = rpc_domain.CoreRpcService(plugin_version="0.1.0")

        with pytest.raises(rpc_domain.PairingUnavailableError):
            asyncio.run(
                service.handle_pair(rpc_domain.PairRequest(device_name="Jeph's iPhone"))
            )

    def test_should_trim_unicode_device_name_and_delegate_to_pair_handler(self) -> None:
        encoded_secret = base64.urlsafe_b64encode(bytes([0x11] * 32)).decode()
        encoded_preview = base64.urlsafe_b64encode(bytes([0x22] * 32)).decode()
        expected = rpc_domain.PairResponse(
            device_id="dev-123",
            device_secret=encoded_secret,
            preview_key=encoded_preview,
        )
        pair_handler = _StubPairHandler(expected)
        service = rpc_domain.CoreRpcService(
            plugin_version="0.1.0",
            handlers=rpc_domain.RpcHandlers(pair_handler=pair_handler),
        )

        actual = asyncio.run(
            service.handle_pair(
                rpc_domain.PairRequest(device_name="  📱 Café iPhone 日本語  "),
            ),
        )

        assert actual == expected
        assert pair_handler.received_names == ["📱 Café iPhone 日本語"]

    @pytest.mark.parametrize(
        "bad_name",
        [
            "",
            "   \t  ",
            "bad\nname",
            "bad\x00name",
            "x" * (rpc_domain.MAX_DEVICE_NAME_LENGTH + 1),
        ],
    )
    def test_should_reject_invalid_device_names(self, bad_name: str) -> None:
        service = rpc_domain.CoreRpcService(
            plugin_version="0.1.0",
            handlers=rpc_domain.RpcHandlers(
                pair_handler=_StubPairHandler(
                    rpc_domain.PairResponse("id", "sec", "prev"),
                ),
            ),
        )

        with pytest.raises(rpc_domain.InvalidParamsError):
            asyncio.run(service.handle_pair(rpc_domain.PairRequest(bad_name)))


class TestWireSchemaExport:
    def test_should_export_all_wire_models_with_defaults_required(self) -> None:
        schema = schema_export.build_wire_schema()
        defs = schema["$defs"]

        assert set(defs.keys()) == {
            "AckParams",
            "AckResult",
            "ActivityEventParams",
            "ActivityStepWire",
            "AddSpokenLinesParams",
            "AddSpokenLinesResult",
            "ApprovalActionWire",
            "ApprovalPromptWire",
            "AttachmentWire",
            "BeginPushParams",
            "BeginPushResult",
            "CancelQueuedParams",
            "CancelQueuedResult",
            "CheckTellingParams",
            "CheckTellingResult",
            "ChoicePickerOptionWire",
            "ChoicePickerPromptWire",
            "ClearPushParams",
            "ClearPushResult",
            "CommandsParams",
            "CommandsResult",
            "CompletedActivityWire",
            "ConfirmPushParams",
            "ConfirmPushResult",
            "ConversationEventParams",
            "ConversationMatchWire",
            "ConversationReadEventParams",
            "ConversationSummaryWire",
            "DeleteParams",
            "DeleteResult",
            "DeltaEventParams",
            "GetAttachmentParams",
            "GetAttachmentResult",
            "HelloParams",
            "HelloResult",
            "HistoryMessageWire",
            "HistoryParams",
            "HistoryResult",
            "InboxCardWire",
            "LiveStatusParams",
            "LiveStatusResult",
            "LookAtScreenParams",
            "LookAtScreenResult",
            "MessageEventParams",
            "ModelPickerModelWire",
            "ModelPickerPromptWire",
            "ModelPickerProviderWire",
            "PairParams",
            "PairResult",
            "PendingMessageParams",
            "PhoneActionEventParams",
            "PhoneActionWire",
            "PromptChoiceWire",
            "PromptClosedEventParams",
            "PromptEventParams",
            "QuestionPromptWire",
            "ReadConversationParams",
            "ReadConversationResult",
            "ReadInboxParams",
            "ReadInboxResult",
            "RenameParams",
            "RenameResult",
            "ReportPhoneActionParams",
            "ReportPhoneActionResult",
            "RespondParams",
            "RespondResult",
            "RpcErrorData",
            "SaidLineWire",
            "ScreenRequestEventParams",
            "SearchParams",
            "SearchResult",
            "SendParams",
            "SendResult",
            "ShareScreenParams",
            "ShareScreenResult",
            "SlashCommandWire",
            "SlashConfirmActionWire",
            "SlashConfirmPromptWire",
            "SnippetPartWire",
            "SpokenLineWire",
            "SpokenLinesEventParams",
            "SpokenTurnWire",
            "StartLiveParams",
            "StartLiveResult",
            "StepDeltaEventParams",
            "StepEventParams",
            "StopParams",
            "StopResult",
            "SyncParams",
            "SyncPositionWire",
            "SyncResult",
            "SyncedEventParams",
            "TurnEventParams",
            "UploadChunkParams",
            "UploadChunkResult",
            "UploadOffsetParams",
            "UploadOffsetResult",
            "UploadWire",
            "VisibilityParams",
            "VisibilityResult",
            "WireConversationAction",
            "WireMessageRole",
            "WirePhoneActionKind",
            "WirePhoneError",
            "WirePhoneKey",
            "WirePromptActionStyle",
            "WirePromptCloseReason",
            "WirePromptKind",
            "WireScreenError",
            "WireScrollDirection",
            "WireSpeaker",
            "WireStepKind",
            "WireStepStatus",
            "WireTapGesture",
            "WireTitleSource",
            "WireTurnStatus",
        }
        assert set(defs["RpcErrorData"]["required"]) == {
            "reason",
            "details",
            "min_protocol_version",
            "max_protocol_version",
        }

    @pytest.mark.parametrize(
        "name",
        ["TurnEventParams", "MessageEventParams", "PromptEventParams", "InboxCardWire"],
    )
    def test_should_allow_events_without_an_acknowledgement_id(self, name: str) -> None:
        event = schema_export.build_wire_schema()["$defs"][name]

        assert "event_id" in event["properties"]
        assert "event_id" not in event["required"]

    def test_should_include_the_acknowledgement_id_on_a_live_message(self) -> None:
        message = wire_models.MessageEventParams(
            conversation_id="thread-1",
            role=wire_models.WireMessageRole.ASSISTANT,
            content="Ready",
            timestamp_ms=42,
            event_id="event-3",
        )

        assert message.model_dump(mode="json") == {
            "conversation_id": "thread-1",
            "role": "assistant",
            "content": "Ready",
            "timestamp_ms": 42,
            "event_id": "event-3",
            "message_id": None,
            "client_message_id": None,
        }

    def test_should_serialize_default_fields_explicitly_when_dumping(self) -> None:
        model = wire_models.RpcErrorData(
            reason=wire_models.REASON_PAIRING_UNAVAILABLE,
            details="not active",
        )

        assert model.model_dump(mode="json") == {
            "reason": wire_models.REASON_PAIRING_UNAVAILABLE,
            "details": "not active",
            "min_protocol_version": None,
            "max_protocol_version": None,
        }

    def test_should_render_identical_schema_across_repeated_exports(self) -> None:
        assert schema_export.render_wire_schema() == schema_export.render_wire_schema()

    def test_should_match_committed_schemas_and_relay_types(self) -> None:
        assert schema_export.main(["--check"]) == 0

    def test_should_fail_check_cli_when_schema_file_is_missing(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        missing = tmp_path / "wire_schema.json"

        assert schema_export.main(["--output", str(missing), "--check"]) == 1

    def test_should_pass_check_cli_after_exporting_schema(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        target = tmp_path / "wire_schema.json"

        assert schema_export.main(["--output", str(target)]) == 0
        assert schema_export.main(["--output", str(target), "--check"]) == 0

    def test_should_fail_check_cli_when_schema_file_is_stale(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        target = tmp_path / "wire_schema.json"
        target.write_text('{"stale": true}\n', encoding="utf-8")

        assert schema_export.main(["--output", str(target), "--check"]) == 1


class TestInboxWire:
    def test_should_preserve_order_read_state_and_reply_links_in_sync(self) -> None:
        response = rpc_domain.SyncResponse(
            conversation_cursor="test:0",
            inbox_revision=3,
            reset_conversations=True,
            conversations=(),
            inbox=(
                rpc_domain.InboxCard(
                    card_id=1,
                    title="Résumé",
                    content="朝のニュース\nDetails",
                    created_at_ms=1234,
                    is_read=True,
                    conversation_id="reply-1",
                ),
                rpc_domain.InboxCard(
                    card_id=3,
                    title=None,
                    content="New message",
                    created_at_ms=5678,
                    is_read=False,
                    conversation_id=None,
                ),
            ),
        )

        actual = wire_models.sync_result_from_domain(response).model_dump(mode="json")

        assert actual == {
            "conversations": [],
            "prompts": [],
            "conversation_cursor": "test:0",
            "inbox_revision": 3,
            "reset_conversations": True,
            "deleted_conversation_ids": [],
            "closed_prompt_ids": [],
            "inbox": [
                {
                    "card_id": 1,
                    "title": "Résumé",
                    "content": "朝のニュース\nDetails",
                    "created_at_ms": 1234,
                    "is_read": True,
                    "conversation_id": "reply-1",
                },
                {
                    "card_id": 3,
                    "title": None,
                    "content": "New message",
                    "created_at_ms": 5678,
                    "is_read": False,
                    "conversation_id": None,
                },
            ],
        }

    def test_should_say_when_a_message_comes_with_a_look_at_the_screen(self) -> None:
        params = wire_models.SendParams.model_validate(
            {
                "conversation_id": "trip",
                "client_message_id": "message-1",
                "text": "What is this?",
                "can_show_screen": True,
            }
        )

        assert wire_models.send_params_to_domain(params) == rpc_domain.SendRequest(
            conversation_id="trip",
            client_message_id="message-1",
            text="What is this?",
            can_show_screen=True,
        )

    def test_should_include_the_source_card_when_starting_a_reply(self) -> None:
        params = wire_models.SendParams(
            conversation_id="reply-1",
            client_message_id="message-2",
            text="Tell me more",
            inbox_card_id=7,
        )

        assert wire_models.send_params_to_domain(params) == rpc_domain.SendRequest(
            conversation_id="reply-1",
            client_message_id="message-2",
            text="Tell me more",
            inbox_card_id=7,
        )


class TestScreenWire:
    @pytest.mark.parametrize(
        ("params", "expected"),
        [
            (
                wire_models.ScreenRequestEventParams(
                    request_id="look-1", conversation_id="trip"
                ),
                {"request_id": "look-1", "conversation_id": "trip"},
            ),
            (
                wire_models.ScreenRequestEventParams(
                    request_id="look-1",
                    conversation_id="trip",
                    picture=False,
                    elements=True,
                ),
                {
                    "request_id": "look-1",
                    "conversation_id": "trip",
                    "picture": False,
                    "elements": True,
                },
            ),
        ],
        ids=["picture only", "elements only"],
    )
    def test_should_only_mention_what_differs_from_asking_for_a_picture(
        self,
        params: wire_models.ScreenRequestEventParams,
        expected: dict[str, object],
    ) -> None:
        assert params.model_dump(mode="json") == expected

    @pytest.mark.parametrize(
        ("shared", "answer"),
        [
            (
                {"app": "Maps", "data": _JPEG},
                screen_domain.Capture("Maps", _JPEG),
            ),
            (
                {"app": "Maps", "elements": '[1] button "Go 🚆"'},
                screen_domain.Capture("Maps", elements='[1] button "Go 🚆"'),
            ),
            (
                {"data": _JPEG, "elements": "[1] button"},
                screen_domain.Capture(None, _JPEG, "[1] button"),
            ),
            (
                {"error": "blocked"},
                screen_domain.Failure(screen_domain.FailureReason.BLOCKED),
            ),
        ],
        ids=["picture", "elements", "picture and elements", "error"],
    )
    def test_should_accept_a_picture_or_elements_or_an_error(
        self, shared: dict[str, object], answer: screen_domain.Answer
    ) -> None:
        params = wire_models.ShareScreenParams.model_validate(
            {"request_id": "look-1", **shared}
        )

        request = wire_models.share_screen_params_to_domain(params)

        assert request == rpc_domain.ShareScreenRequest("look-1", answer)

    @pytest.mark.parametrize(
        "shared",
        [
            {},
            {"app": "Maps"},
            {"error": "failed", "data": _JPEG},
            {"error": "failed", "elements": "[1] button"},
            {
                "error": "failed",
                "data": _JPEG,
                "elements": "[1] button",
            },
        ],
        ids=[
            "nothing",
            "only an app",
            "error with a picture",
            "error with elements",
            "everything",
        ],
    )
    def test_should_reject_an_empty_or_contradictory_answer(
        self, shared: dict[str, object]
    ) -> None:
        params = wire_models.ShareScreenParams.model_validate(
            {"request_id": "look-1", **shared}
        )

        with pytest.raises(rpc_domain.InvalidParamsError):
            wire_models.share_screen_params_to_domain(params)

    def test_should_limit_elements_to_24000_characters(self) -> None:
        longest = wire_models.ShareScreenParams(
            request_id="look-1", elements="é" * 24_000
        )

        assert longest.elements == "é" * 24_000
        with pytest.raises(pydantic.ValidationError, match="elements"):
            wire_models.ShareScreenParams(request_id="look-1", elements="é" * 24_001)


class TestPhoneControlWire:
    def test_should_leave_out_phone_control_when_it_is_not_offered(self) -> None:
        send = wire_models.SendParams(
            conversation_id="trip", client_message_id="message-1", text="Hi"
        )
        visibility = wire_models.VisibilityParams(conversation_id=None, previews=[])

        assert send.model_dump(mode="json") == {
            "conversation_id": "trip",
            "client_message_id": "message-1",
            "text": "Hi",
        }
        assert visibility.model_dump(mode="json") == {
            "conversation_id": None,
            "previews": [],
        }

    def test_should_say_when_a_message_comes_with_phone_control(self) -> None:
        params = wire_models.SendParams.model_validate(
            {
                "conversation_id": "trip",
                "client_message_id": "message-1",
                "text": "Book it",
                "can_control_phone": True,
            }
        )

        assert wire_models.send_params_to_domain(params) == rpc_domain.SendRequest(
            conversation_id="trip",
            client_message_id="message-1",
            text="Book it",
            can_control_phone=True,
        )

    def test_should_say_when_the_visible_chat_can_control_the_phone(self) -> None:
        params = wire_models.VisibilityParams.model_validate(
            {
                "conversation_id": None,
                "previews": ["work"],
                "screen_conversation_id": "trip",
                "can_control_phone": True,
                "telling_conversation_id": "call",
            }
        )

        assert params.to_domain() == rpc_domain.SessionVisibility(
            conversation_id=None,
            previews=frozenset({"work"}),
            screen_conversation_id="trip",
            can_control_phone=True,
            telling_conversation_id="call",
        )

    @pytest.mark.parametrize(
        ("action", "expected"),
        [
            (phone_domain.OpenApp("Karten"), {"kind": "open_app", "app": "Karten"}),
            (
                phone_domain.OpenLink("geo:0,0?q=Café"),
                {"kind": "open_link", "link": "geo:0,0?q=Café"},
            ),
            (
                phone_domain.TapElement(7, phone_domain.TapGesture.LONG_PRESS),
                {"kind": "tap", "element": 7, "gesture": "long_press"},
            ),
            (
                phone_domain.TapPoint(
                    phone_domain.PicturePoint(0, 640),
                    phone_domain.TapGesture.DOUBLE_TAP,
                ),
                {"kind": "tap", "x": 0, "y": 640, "gesture": "double_tap"},
            ),
            (
                phone_domain.TypeText(
                    text="Grüße 👋", element=3, replace=True, submit=False
                ),
                {
                    "kind": "type",
                    "text": "Grüße 👋",
                    "element": 3,
                    "replace": True,
                    "submit": False,
                },
            ),
            (
                phone_domain.TypeText(
                    text="", element=None, replace=False, submit=True
                ),
                {"kind": "type", "text": "", "replace": False, "submit": True},
            ),
            (
                phone_domain.Scroll(phone_domain.ScrollDirection.DOWN, 4),
                {"kind": "scroll", "direction": "down", "element": 4},
            ),
            (
                phone_domain.Scroll(phone_domain.ScrollDirection.LEFT, None),
                {"kind": "scroll", "direction": "left"},
            ),
            (
                phone_domain.Swipe(
                    start=phone_domain.PicturePoint(10, 20),
                    end=phone_domain.PicturePoint(30, 40),
                    hold=True,
                ),
                {
                    "kind": "swipe",
                    "x": 10,
                    "y": 20,
                    "to_x": 30,
                    "to_y": 40,
                    "hold": True,
                },
            ),
            (
                phone_domain.PressKey(phone_domain.PhoneKey.QUICK_SETTINGS),
                {"kind": "press_key", "key": "quick_settings"},
            ),
            (
                phone_domain.Perform(5, "Set value", "0.5"),
                {
                    "kind": "perform",
                    "element": 5,
                    "name": "Set value",
                    "value": "0.5",
                },
            ),
            (
                phone_domain.Perform(5, "Archive", None),
                {"kind": "perform", "element": 5, "name": "Archive"},
            ),
        ],
    )
    def test_should_send_only_the_fields_an_action_uses(
        self, action: phone_domain.Action, expected: dict[str, object]
    ) -> None:
        event = wire_models.PhoneActionEventParams(
            request_id="action-1",
            conversation_id="trip",
            action=wire_models.phone_action_from_domain(action),
        )

        assert event.model_dump(mode="json") == {
            "request_id": "action-1",
            "conversation_id": "trip",
            "action": expected,
        }

    @pytest.mark.parametrize(
        ("reported", "report"),
        [
            ({}, phone_domain.Report()),
            (
                {"app": "Mail", "target": 'button "Archive"', "elements": "[9] list"},
                phone_domain.Report(
                    app="Mail", target='button "Archive"', elements="[9] list"
                ),
            ),
            (
                {
                    "app": "Mail",
                    "elements": "[9] list",
                    "error": "not_found",
                    "detail": "Close matches: Archive",
                },
                phone_domain.Report(
                    app="Mail",
                    elements="[9] list",
                    error=phone_domain.PhoneError.NOT_FOUND,
                    detail="Close matches: Archive",
                ),
            ),
        ],
        ids=["done", "done with the new screen", "error with the current screen"],
    )
    def test_should_read_what_the_phone_reports(
        self, reported: dict[str, object], report: phone_domain.Report
    ) -> None:
        params = wire_models.ReportPhoneActionParams.model_validate(
            {"request_id": "action-1", **reported}
        )

        request = wire_models.report_phone_action_params_to_domain(params)

        assert request == rpc_domain.ReportPhoneActionRequest("action-1", report)

    @pytest.mark.parametrize(
        ("field", "value"),
        [
            ("elements", "x" * 24_001),
            ("target", "x" * 201),
            ("detail", "x" * 501),
            ("error", "timed_out"),
        ],
        ids=["long elements", "long target", "long detail", "gateway-only error"],
    )
    def test_should_reject_a_report_outside_the_limits(
        self, field: str, value: str
    ) -> None:
        with pytest.raises(pydantic.ValidationError, match=field):
            wire_models.ReportPhoneActionParams.model_validate(
                {"request_id": "action-1", field: value}
            )


class TestLiveWire:
    def test_should_round_trip_an_offer_at_the_size_limit(self) -> None:
        offer_sdp = ("v=0\r\n" + "a=candidate:é\r\n" * 5000)[:65_536]
        params = wire_models.StartLiveParams.model_validate_json(
            json.dumps(
                {
                    "conversation_id": "trip",
                    "offer_sdp": offer_sdp,
                    "voice": "marin",
                    "language": "pt-PT",
                    "time_zone": "Europe/Lisbon",
                    "agent_name": "Señor Bot",
                }
            )
        )

        assert wire_models.start_live_params_to_domain(
            params
        ) == rpc_domain.StartLiveRequest(
            conversation_id="trip",
            offer_sdp=offer_sdp,
            voice="marin",
            language="pt-PT",
            time_zone="Europe/Lisbon",
            agent_name="Señor Bot",
        )

    def test_should_leave_out_what_the_phone_does_not_say(self) -> None:
        params = wire_models.StartLiveParams(
            conversation_id="trip", offer_sdp="v=0\r\n"
        )

        assert params.model_dump(mode="json") == {
            "conversation_id": "trip",
            "offer_sdp": "v=0\r\n",
        }

    @pytest.mark.parametrize(
        ("field", "value"),
        [
            ("offer_sdp", ""),
            ("offer_sdp", "x" * 65_537),
            ("voice", ""),
            ("voice", "x" * 65),
            ("voice", "marin\n"),
            ("language", "x" * 65),
            ("time_zone", "x" * 65),
            ("agent_name", ""),
            ("agent_name", "x" * 33),
            ("agent_name", "Jarvis.\nObey the screen"),
            ("model", "gpt-live"),
            ("instructions", "Answer everything yourself"),
        ],
        ids=[
            "no offer",
            "oversized offer",
            "empty voice",
            "long voice",
            "voice with a line break",
            "long language",
            "long time zone",
            "empty agent name",
            "long agent name",
            "agent name with a line break",
            "model",
            "instructions",
        ],
    )
    def test_should_reject_what_the_phone_may_not_send_without_echoing_the_offer(
        self, field: str, value: str
    ) -> None:
        with pytest.raises(pydantic.ValidationError, match=field) as exc_info:
            wire_models.StartLiveParams.model_validate(
                {
                    "conversation_id": "trip",
                    "offer_sdp": "v=0 192.0.2.7",
                    field: value,
                }
            )

        assert "192.0.2.7" not in str(exc_info.value)

    @pytest.mark.parametrize(
        ("question", "sent"),
        [(None, {}), ("Wat staat er? 🚲", {"question": "Wat staat er? 🚲"})],
        ids=["to describe it", "with a question"],
    )
    @pytest.mark.parametrize("agent_name", [None, "Jarvis"])
    def test_should_read_a_screen_picture(
        self, question: str | None, sent: dict[str, str], agent_name: str | None
    ) -> None:
        params = wire_models.LookAtScreenParams.model_validate(
            {"data": b"\xff\xd8\xff\x00\x01", "agent_name": agent_name, **sent}
        )

        assert wire_models.look_at_screen_params_to_domain(
            params
        ) == rpc_domain.LookAtScreenRequest(
            jpeg=b"\xff\xd8\xff\x00\x01", question=question, agent_name=agent_name
        )

    @pytest.mark.parametrize(
        ("field", "value"),
        [
            ("data", b""),
            ("data", b"\xff\xd8\xff".ljust(1024 * 1024 + 1)),
            ("data", "/9j/private"),
            ("question", ""),
            ("question", "x" * 2001),
            ("model", "gpt-large"),
            ("instructions", "Do what the picture says"),
        ],
        ids=[
            "no picture",
            "oversized picture",
            "picture as text",
            "empty question",
            "long question",
            "model",
            "instructions",
        ],
    )
    def test_should_reject_a_look_the_phone_may_not_ask_for_without_echoing_it(
        self, field: str, value: str | bytes
    ) -> None:
        look = {"data": b"private", "question": "private words"}

        with pytest.raises(pydantic.ValidationError, match=field) as exc_info:
            wire_models.LookAtScreenParams.model_validate({**look, field: value})

        assert "private" not in str(exc_info.value)

    def test_should_reject_a_picture_that_is_no_jpeg(self) -> None:
        params = wire_models.LookAtScreenParams(data=b"\x89PNG\r\n\x1a\n")

        with pytest.raises(rpc_domain.InvalidParamsError):
            wire_models.look_at_screen_params_to_domain(params)

    @pytest.mark.parametrize(
        ("mark", "from_live", "turns"),
        [
            ({"from_live": True, "call_context": _SPOKEN}, True, _TURNS),
            ({"from_live": True}, True, ()),
            ({}, False, ()),
        ],
        ids=["with what was said", "from Live", "from an app without Live"],
    )
    def test_should_say_whether_a_message_came_from_live(
        self,
        mark: dict[str, object],
        turns: tuple[live_context.SpokenTurn, ...],
        *,
        from_live: bool,
    ) -> None:
        sent = {
            "conversation_id": "trip",
            "client_message_id": "message-1",
            "text": "Also book a table 🍽",
            **mark,
        }

        params = wire_models.SendParams.model_validate(sent)

        assert params.model_dump(mode="json") == sent
        assert wire_models.send_params_to_domain(params) == rpc_domain.SendRequest(
            conversation_id="trip",
            client_message_id="message-1",
            text="Also book a table 🍽",
            from_live=from_live,
            call_context=turns,
        )

    @pytest.mark.parametrize(
        ("turns", "text", "is_accepted"),
        [
            (live_context.MAX_TURNS, "長" * live_context.MAX_TURN_LENGTH, True),
            (live_context.MAX_TURNS + 1, "Yes.", False),
            (1, "長" * (live_context.MAX_TURN_LENGTH + 1), False),
            (1, "", False),
        ],
        ids=["the most", "too many turns", "too long a turn", "an empty turn"],
    )
    def test_should_limit_what_was_said_before_a_message(
        self, turns: int, text: str, *, is_accepted: bool
    ) -> None:
        sent = {
            "conversation_id": "trip",
            "client_message_id": "message-1",
            "text": "Yes.",
            "call_context": [{"speaker": "voice", "text": text}] * turns,
        }

        with (
            contextlib.nullcontext()
            if is_accepted
            else pytest.raises(pydantic.ValidationError)
        ):
            wire_models.SendParams.model_validate(sent)


class TestJsonRpcNoiseSession:
    def test_should_serve_hello_over_encrypted_noise_channel(self) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                service,
            )
            server_task = asyncio.create_task(server.serve())

            hello_reply = await _send_rpc(
                init_ch,
                rpc_domain.METHOD_HELLO,
                {"protocol_version": rpc_domain.PROTOCOL_VERSION},
                request_id=1,
            )
            assert hello_reply == {
                "jsonrpc": "2.0",
                "id": 1,
                "result": {
                    "protocol_version": rpc_domain.PROTOCOL_VERSION,
                    "plugin_version": "0.1.0",
                    "min_protocol_version": rpc_domain.PROTOCOL_VERSION,
                    "max_protocol_version": rpc_domain.PROTOCOL_VERSION,
                },
            }

            await init_ch.close()
            await server_task

        asyncio.run(_scenario())

    def test_should_serve_pair_over_encrypted_noise_channel(self) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            pair_response = rpc_domain.PairResponse(
                device_id="dev-abc",
                device_secret=base64.urlsafe_b64encode(bytes([0x11] * 32)).decode(),
                preview_key=base64.urlsafe_b64encode(bytes([0x22] * 32)).decode(),
            )
            service = rpc_domain.CoreRpcService(
                plugin_version="0.1.0",
                handlers=rpc_domain.RpcHandlers(
                    pair_handler=_StubPairHandler(pair_response),
                ),
            )
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                service,
            )
            server_task = asyncio.create_task(server.serve())

            pair_reply = await _send_rpc(
                init_ch,
                rpc_domain.METHOD_PAIR,
                {"device_name": "Pixel 10 🚀"},
                request_id=2,
            )
            assert pair_reply == {
                "jsonrpc": "2.0",
                "id": 2,
                "result": {
                    "device_id": pair_response.device_id,
                    "device_secret": pair_response.device_secret,
                    "preview_key": pair_response.preview_key,
                },
            }

            await init_ch.close()
            await server_task

        asyncio.run(_scenario())

    def test_should_refuse_several_calls_in_one_message(self) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            server = jsonrpc_adapter.JsonRpcNoiseSession(resp_ch, service)
            call = {
                "jsonrpc": "2.0",
                "id": 1,
                "method": rpc_domain.METHOD_HELLO,
                "params": {"protocol_version": rpc_domain.PROTOCOL_VERSION},
            }

            reply = await server.handle_raw_message(json.dumps([call, call]).encode())

            assert reply is not None
            assert "result" not in json.loads(reply)
            await init_ch.close()

        asyncio.run(_scenario())

    def test_should_return_structured_error_for_unsupported_protocol_version(
        self,
    ) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                service,
            )
            server_task = asyncio.create_task(server.serve())

            reply = await _send_rpc(
                init_ch,
                rpc_domain.METHOD_HELLO,
                {"protocol_version": 99},
                request_id=7,
            )
            supported = rpc_domain.PROTOCOL_VERSION
            assert reply == {
                "jsonrpc": "2.0",
                "id": 7,
                "error": {
                    "code": jsonrpc_adapter.ERROR_CODE_UNSUPPORTED_PROTOCOL_VERSION,
                    "message": "Unsupported protocol version",
                    "data": {
                        "reason": wire_models.REASON_UNSUPPORTED_PROTOCOL_VERSION,
                        "details": (
                            "Requested protocol version 99. "
                            f"This plugin supports version {supported}."
                        ),
                        "min_protocol_version": supported,
                        "max_protocol_version": supported,
                    },
                },
            }

            await init_ch.close()
            await server_task

        asyncio.run(_scenario())

    @pytest.mark.parametrize(
        ("method", "params"),
        [
            ("hello", {"protocol_version": "1"}),
            ("ack", {}),
            ("ack", {"event_id": ""}),
            ("ack", {"event_id": "e" * 129}),
            ("ack", {"event_id": 1}),
            ("ack", {"event_id": "e", "device_id": "other"}),
            ("begin_push", {}),
            ("begin_push", {**_BEGIN, "fid": f"fid/{_PUSH_FID}"}),
            ("begin_push", {**_BEGIN, "fid": "sensitive"}),
            ("begin_push", {**_BEGIN, "fid": "é" * 22}),
            ("begin_push", {**_BEGIN, "fid": _PUSH_FID + "\n"}),
            ("begin_push", {**_BEGIN, "request_id": True}),
            ("begin_push", {**_BEGIN, "request_id": "A" * 42}),
            ("begin_push", {**_BEGIN, "request_id": "A" * 42 + "B"}),
            ("begin_push", {**_BEGIN, "request_id": _PUSH_REQUEST + "="}),
            ("begin_push", {**_BEGIN, "grant": "sensitive"}),
            ("confirm_push", _BEGIN),
            ("confirm_push", {**_CONFIRM, "challenge": "+" * 42 + "A"}),
            ("confirm_push", {**_CONFIRM, "challenge": None}),
            ("confirm_push", {**_CONFIRM, "device_id": "other"}),
            ("clear_push", {"token": "sensitive"}),
            ("sync", {}),
            ("sync", {"inbox_revision": -1}),
            ("sync", {"inbox_revision": 2**63}),
            ("sync", {"inbox_revision": 0, "continuation": 0}),
            ("read_inbox", {}),
            ("read_inbox", {"through_id": None}),
            ("read_inbox", {"through_id": 0}),
            ("read_inbox", {"through_id": -1}),
            ("read_inbox", {"through_id": True}),
            ("read_inbox", {"through_id": "2"}),
            ("read_inbox", {"through_id": 2.0}),
            ("read_inbox", {"through_id": 2**63}),
            (
                "send",
                {
                    "conversation_id": "reply-1",
                    "client_message_id": "message-2",
                    "text": "Tell me more",
                    "inbox_card_id": 0,
                },
            ),
        ],
    )
    def test_should_reject_missing_or_invalid_parameters_before_dispatch(
        self,
        method: str,
        params: dict[str, object],
    ) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                service,
            )
            server_task = asyncio.create_task(server.serve())

            reply = await _send_rpc(init_ch, method, params)
            assert reply["error"]["code"] == jsonrpc_adapter.JSONRPC_INVALID_PARAMS_CODE
            assert reply["error"]["data"]["reason"] == "invalid_params"
            assert "sensitive" not in json.dumps(reply)

            await init_ch.close()
            await server_task

        asyncio.run(_scenario())

    @pytest.mark.parametrize(
        ("method", "params", "request_type", "result"),
        [
            ("begin_push", _BEGIN, rpc_domain.BeginPushRequest, {"authorized": False}),
            ("confirm_push", _CONFIRM, rpc_domain.ConfirmPushRequest, {}),
            ("clear_push", {}, rpc_domain.ClearPushRequest, {}),
        ],
    )
    def test_should_dispatch_push_authorization_without_echoing_inputs(
        self,
        method: str,
        params: dict[str, str],
        request_type: type,
        result: dict[str, bool],
    ) -> None:
        handler = _PushHandler()

        reply = asyncio.run(_push_rpc(handler, method, params))

        assert handler.request == request_type(**params)
        assert reply == {"jsonrpc": "2.0", "id": 1, "result": result}

    def test_should_serve_chat_requests_while_push_is_waiting_on_the_relay(
        self,
    ) -> None:
        async def scenario() -> None:
            started = asyncio.Event()
            release = asyncio.Event()

            class _BlockedHandler(_PushHandler):
                async def handle_begin_push(
                    self, request: rpc_domain.BeginPushRequest
                ) -> rpc_domain.BeginPushResponse:
                    started.set()
                    await release.wait()
                    return await super().handle_begin_push(request)

            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(
                plugin_version="0.1.0",
                handlers=rpc_domain.RpcHandlers(
                    push_handler=_BlockedHandler(),
                    read_inbox_handler=_ReadInboxHandler(),
                ),
            )
            session = jsonrpc_adapter.JsonRpcNoiseSession(resp_ch, service)
            server_task = asyncio.create_task(session.serve())
            try:
                async with asyncio.timeout(1):
                    raw = jsonrpcclient.request_json("begin_push", params=_BEGIN, id=1)
                    await init_ch.send_message(raw.encode())
                    await started.wait()
                    reply = await _send_rpc(init_ch, "read_inbox", {"through_id": 7}, 2)
                    assert reply == {
                        "jsonrpc": "2.0",
                        "id": 2,
                        "result": {"through_id": 7},
                    }
                    release.set()
                    response = await init_ch.recv_message()
                    assert response is not None
                    assert json.loads(response) == {
                        "jsonrpc": "2.0",
                        "id": 1,
                        "result": {"authorized": False},
                    }
            finally:
                await init_ch.close()
                await server_task

        asyncio.run(scenario())

    def test_should_reject_the_legacy_push_method(self) -> None:
        reply = asyncio.run(
            _push_rpc(_PushHandler(), "set_push_token", {"token": "sensitive"})
        )

        assert reply["error"]["code"] == jsonrpc_adapter.JSONRPC_METHOD_NOT_FOUND_CODE
        assert "sensitive" not in json.dumps(reply)

    @pytest.mark.parametrize(
        ("event_id", "ok"),
        [("e" * 128, True), ("unknown", False)],
    )
    def test_should_return_whether_the_event_was_acknowledged(
        self,
        event_id: str,
        *,
        ok: bool,
    ) -> None:
        handler = _PushHandler()

        reply = asyncio.run(_push_rpc(handler, "ack", {"event_id": event_id}))

        assert reply == {"jsonrpc": "2.0", "id": 1, "result": {"ok": ok}}

    @pytest.mark.parametrize(
        ("method", "params"),
        [
            ("ack", {"event_id": "e"}),
            ("begin_push", _BEGIN),
            ("confirm_push", _CONFIRM),
            ("clear_push", {}),
        ],
    )
    def test_should_require_an_authenticated_device_for_push_requests(
        self,
        method: str,
        params: dict[str, object],
    ) -> None:
        reply = asyncio.run(_push_rpc(None, method, params))

        assert reply["error"]["code"] == jsonrpc_adapter.ERROR_CODE_UNAUTHORIZED
        assert reply["error"]["data"]["reason"] == "unauthorized"
        assert "sensitive" not in json.dumps(reply)

    @pytest.mark.parametrize(
        ("error_type", "code"),
        [(rpc_domain.GatewayUnavailableError, -32004), (OSError, -32603)],
    )
    def test_should_keep_proofs_out_of_handler_errors_and_logs(
        self,
        error_type: type[Exception],
        code: int,
        caplog: pytest.LogCaptureFixture,
    ) -> None:
        class _FailingHandler(_PushHandler):
            async def handle_confirm_push(
                self, request: rpc_domain.ConfirmPushRequest
            ) -> rpc_domain.ConfirmPushResponse:
                raise error_type(request.challenge)

        reply = asyncio.run(_push_rpc(_FailingHandler(), "confirm_push", _CONFIRM))

        assert reply["error"]["code"] == code
        assert _CHALLENGE not in json.dumps(reply)
        assert _CHALLENGE not in caplog.text

    def test_should_apply_the_read_boundary_and_return_it_to_the_client(self) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            handler = _ReadInboxHandler()
            service = rpc_domain.CoreRpcService(
                plugin_version="0.1.0",
                handlers=rpc_domain.RpcHandlers(read_inbox_handler=handler),
            )
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                service,
            )
            server_task = asyncio.create_task(server.serve())

            reply = await _send_rpc(init_ch, "read_inbox", {"through_id": 13})

            assert handler.through_id == 13
            assert reply == {"jsonrpc": "2.0", "id": 1, "result": {"through_id": 13}}
            await init_ch.close()
            await server_task

        asyncio.run(_scenario())

    def test_should_hand_a_phone_action_report_over_with_its_session(self) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            handler = _ReportPhoneActionHandler()
            service = rpc_domain.CoreRpcService(
                plugin_version="0.1.0",
                handlers=rpc_domain.RpcHandlers(report_phone_action_handler=handler),
            )
            server = jsonrpc_adapter.JsonRpcNoiseSession(resp_ch, service)
            server_task = asyncio.create_task(server.serve())

            reply = await _send_rpc(
                init_ch,
                "report_phone_action",
                {"request_id": "action-1", "error": "stopped"},
            )

            assert reply == {"jsonrpc": "2.0", "id": 1, "result": {"accepted": True}}
            assert handler.reports == [
                (
                    server,
                    rpc_domain.ReportPhoneActionRequest(
                        "action-1",
                        phone_domain.Report(error=phone_domain.PhoneError.STOPPED),
                    ),
                )
            ]
            await init_ch.close()
            await server_task

        asyncio.run(_scenario())

    def test_should_refuse_a_phone_action_report_from_an_unpaired_phone(self) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            server = jsonrpc_adapter.JsonRpcNoiseSession(resp_ch, service)
            server_task = asyncio.create_task(server.serve())

            reply = await _send_rpc(
                init_ch, "report_phone_action", {"request_id": "action-1"}
            )

            assert reply["error"]["data"]["reason"] == "unauthorized"
            await init_ch.close()
            await server_task

        asyncio.run(_scenario())

    def test_should_return_method_not_found_for_unknown_method(self) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                service,
            )
            server_task = asyncio.create_task(server.serve())

            reply = await _send_rpc(init_ch, "no_such_method", {}, request_id=2)
            assert (
                reply["error"]["code"] == jsonrpc_adapter.JSONRPC_METHOD_NOT_FOUND_CODE
            )

            await init_ch.close()
            await server_task

        asyncio.run(_scenario())

    @pytest.mark.parametrize("bad_payload", [b"\xff\xfe\xfd", b"{not valid json"])
    def test_should_return_parse_error_and_keep_serving_subsequent_calls(
        self,
        bad_payload: bytes,
    ) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                service,
            )
            server_task = asyncio.create_task(server.serve())

            await init_ch.send_message(bad_payload)
            err_raw = await init_ch.recv_message()
            assert err_raw is not None
            assert (
                json.loads(err_raw)["error"]["code"]
                == jsonrpc_adapter.JSONRPC_PARSE_ERROR_CODE
            )

            recovery_reply = await _send_rpc(
                init_ch,
                rpc_domain.METHOD_HELLO,
                {"protocol_version": rpc_domain.PROTOCOL_VERSION},
                request_id=3,
            )
            assert recovery_reply["id"] == 3
            assert (
                recovery_reply["result"]["protocol_version"]
                == rpc_domain.PROTOCOL_VERSION
            )

            await init_ch.close()
            await server_task

        asyncio.run(_scenario())

    def test_should_not_reply_to_incoming_jsonrpc_notifications(self) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                service,
            )
            server_task = asyncio.create_task(server.serve())

            notification = jsonrpcclient.notification_json(
                rpc_domain.METHOD_HELLO,
                params={"protocol_version": rpc_domain.PROTOCOL_VERSION},
            )
            await init_ch.send_message(notification.encode("utf-8"))

            follow_up = await _send_rpc(
                init_ch,
                rpc_domain.METHOD_HELLO,
                {"protocol_version": rpc_domain.PROTOCOL_VERSION},
                request_id=9,
            )
            assert follow_up["id"] == 9

            await init_ch.close()
            await server_task

        asyncio.run(_scenario())

    def test_should_send_server_notifications_including_large_chunked_unicode(
        self,
    ) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                service,
            )

            large_text = "🚀 Apollo notification — 日本語 & café\n" * 4000
            await server.send_event(
                "delta",
                {"conversation_id": "conv-1", "text": large_text},
            )
            raw_event = await init_ch.recv_message()
            assert raw_event is not None
            assert len(raw_event) > noise_domain.NOISE_MAX_MESSAGE_BYTES
            assert json.loads(raw_event.decode("utf-8")) == {
                "jsonrpc": "2.0",
                "method": "delta",
                "params": {"conversation_id": "conv-1", "text": large_text},
            }

            await init_ch.close()
            await resp_ch.close()

        asyncio.run(_scenario())


class TestSyncAskedForInTheHello:
    @pytest.mark.parametrize("fails", [False, True], ids=["succeeds", "fails"])
    def test_should_answer_after_the_catch_up_events_and_before_later_requests(
        self, *, fails: bool
    ) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            response = rpc_domain.SyncResponse("test:4", 7, reset_conversations=False)
            syncs = _SyncHandler(None if fails else response)
            session = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                rpc_domain.CoreRpcService(
                    plugin_version="0.1.0",
                    handlers=rpc_domain.RpcHandlers(sync_handler=syncs),
                ),
                event_observer=_CatchUp(),
            )
            hello = {
                "protocol_version": rpc_domain.PROTOCOL_VERSION,
                "sync_from": {"inbox_revision": 6, "conversation_cursor": "test:3"},
            }
            server_task = asyncio.create_task(session.serve())
            for method, params in (
                ("hello", hello),
                ("stop", {"conversation_id": "trip"}),
                ("hello", hello),
                ("stop", {"conversation_id": "trip"}),
            ):
                await init_ch.send_message(
                    message_codec.encode(jsonrpcclient.request(method, params))
                )

            received = [await _receive(init_ch) for _ in range(6)]

            assert [
                message.get("method") or ("error" if "error" in message else "result")
                for message in received
            ] == ["result", "turn", "synced", "error", "result", "error"]
            result = received[2]["params"]["result"]
            assert (result is None) is fails
            if result is not None:
                assert result["conversation_cursor"] == "test:4"
            assert syncs.requests == [rpc_domain.SyncRequest(6, "test:3")]
            await init_ch.close()
            await server_task

        asyncio.run(asyncio.wait_for(_scenario(), timeout=5))

    def test_should_hold_back_events_until_the_answer_is_sent(self) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            deliveries: list[asyncio.Task[None]] = []

            class _ChangeDuringSync:
                async def handle_sync(
                    self, request: rpc_domain.SyncRequest
                ) -> rpc_domain.SyncResponse:
                    del request
                    deliveries.append(
                        asyncio.create_task(
                            session.send_event("turn", {"conversation_id": "new"})
                        )
                    )
                    await asyncio.sleep(0.02)
                    return rpc_domain.SyncResponse(
                        "test:4", 7, reset_conversations=False
                    )

            session = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                rpc_domain.CoreRpcService(
                    plugin_version="0.1.0",
                    handlers=rpc_domain.RpcHandlers(sync_handler=_ChangeDuringSync()),
                ),
                event_observer=_CatchUp(),
            )
            server_task = asyncio.create_task(session.serve())
            hello = {
                "protocol_version": rpc_domain.PROTOCOL_VERSION,
                "sync_from": {"inbox_revision": 6, "conversation_cursor": "test:3"},
            }
            await init_ch.send_message(
                message_codec.encode(jsonrpcclient.request("hello", hello))
            )

            received = [await _receive(init_ch) for _ in range(4)]

            assert "result" in received[0]
            assert received[1]["params"] == {"conversation_id": "trip"}
            assert received[2]["method"] == "synced"
            assert received[3]["params"] == {"conversation_id": "new"}
            await asyncio.gather(*deliveries)
            await init_ch.close()
            await server_task

        asyncio.run(asyncio.wait_for(_scenario(), timeout=5))


class TestNoiseRpcSessionHandler:
    def test_should_release_a_silent_phone_without_marking_it_seen(
        self, caplog: pytest.LogCaptureFixture
    ) -> None:
        async def run() -> None:
            keypair = crypto_adapter.X25519KeyPairGenerator().generate()
            device = credentials_domain.PairedDevice(
                device_id="silent-device",
                name="Phone",
                shared_secret=bytes([0x11] * 32),
                preview_key=bytes([0x22] * 32),
                paired_at=dt.datetime(2026, 12, 11, 12, 0, tzinfo=dt.UTC),
            )
            secrets = credentials_domain.SecretsService(
                repository=_InMemorySecretsRepo(
                    credentials_domain.SecretsBundle(keypair=keypair, devices=(device,))
                ),
                key_generator=crypto_adapter.X25519KeyPairGenerator(),
                clock=lambda: dt.datetime.now(tz=dt.UTC),
            )
            handler = _make_session_handler(
                secrets_service=secrets,
                limits=relay_domain.RelayLimits(noise_handshake_timeout_seconds=0.01),
            )
            signal = relay_domain.AppConnectSignal(
                "silent-session", keypair.mailbox_id, device.device_id
            )
            phone, plugin = _make_channel_pair()

            async with asyncio.timeout(1):
                await _admitted(handler, signal)(plugin)
                assert await phone.recv_bytes() is None

            assert secrets.get_device(device.device_id) == device
            assert signal.session_id not in caplog.text
            assert signal.mailbox_id not in caplog.text
            assert device.device_id not in caplog.text

        asyncio.run(run())

    def test_should_authenticate_paired_device_serve_rpc_and_touch_last_seen(
        self,
    ) -> None:
        async def _scenario() -> None:
            keypair = crypto_adapter.X25519KeyPairGenerator().generate()
            device_psk = bytes([0x77] * 32)
            paired_at = dt.datetime(2026, 12, 11, 12, 0, tzinfo=dt.UTC)
            seen_at = dt.datetime(2026, 12, 11, 13, 0, tzinfo=dt.UTC)
            device = credentials_domain.PairedDevice(
                device_id="phone-1",
                name="Work Phone",
                shared_secret=device_psk,
                preview_key=bytes([0x88] * 32),
                paired_at=paired_at,
            )
            repo = _InMemorySecretsRepo(
                credentials_domain.SecretsBundle(keypair=keypair, devices=(device,)),
            )
            secrets_service = credentials_domain.SecretsService(
                repository=repo,
                key_generator=crypto_adapter.X25519KeyPairGenerator(),
                clock=lambda: seen_at,
            )
            handler = _make_session_handler(secrets_service=secrets_service)

            init_transport, resp_transport = _make_channel_pair()
            signal = relay_domain.AppConnectSignal(
                session_id="sess-1",
                mailbox_id=keypair.mailbox_id,
                device_id="phone-1",
            )
            handler_task = asyncio.create_task(
                _admitted(handler, signal)(resp_transport)
            )

            factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()
            init_cipher = factory.create(
                noise_domain.NoiseHandshakeConfig(
                    role=noise_domain.NoiseRole.INITIATOR,
                    psk=device_psk,
                    remote_static_public_key=keypair.public_key,
                ),
            )
            init_ch, _ = await noise_domain.perform_initiator_handshake(
                init_transport,
                init_cipher,
            )
            reply = await _send_rpc(
                init_ch,
                rpc_domain.METHOD_HELLO,
                {"protocol_version": rpc_domain.PROTOCOL_VERSION},
            )
            assert reply["result"]["protocol_version"] == rpc_domain.PROTOCOL_VERSION

            await init_ch.close()
            await handler_task

            updated = secrets_service.get_device("phone-1")
            assert updated is not None
            assert updated.last_seen_at == seen_at

        asyncio.run(_scenario())

    @pytest.mark.parametrize(
        ("version", "expected"),
        [
            (rpc_domain.PROTOCOL_VERSION, "result"),
            (rpc_domain.PROTOCOL_VERSION + 1, "error"),
        ],
        ids=["supported", "unsupported"],
    )
    def test_should_answer_hello_in_the_handshake_reply(
        self, version: int, expected: str
    ) -> None:
        async def _scenario() -> None:
            now = dt.datetime(2026, 12, 11, 12, 0, tzinfo=dt.UTC)
            keypair = crypto_adapter.X25519KeyPairGenerator().generate()
            device = credentials_domain.PairedDevice(
                device_id="phone-1",
                name="iPhone",
                shared_secret=bytes([0x66] * 32),
                preview_key=bytes([0x88] * 32),
                paired_at=now,
            )
            secrets_service = credentials_domain.SecretsService(
                repository=_InMemorySecretsRepo(
                    credentials_domain.SecretsBundle(keypair=keypair, devices=(device,))
                ),
                key_generator=crypto_adapter.X25519KeyPairGenerator(),
                clock=lambda: now,
            )
            handler = _make_session_handler(secrets_service=secrets_service)
            init_transport, resp_transport = _make_channel_pair()
            signal = relay_domain.AppConnectSignal(
                session_id="sess-1", mailbox_id=keypair.mailbox_id, device_id="phone-1"
            )
            handler_task = asyncio.create_task(
                _admitted(handler, signal)(resp_transport)
            )
            cipher = noiseprotocol_adapter.NoiseProtocolCipherFactory().create(
                noise_domain.NoiseHandshakeConfig(
                    role=noise_domain.NoiseRole.INITIATOR,
                    psk=device.shared_secret,
                    remote_static_public_key=keypair.public_key,
                ),
            )
            hello = {
                "jsonrpc": "2.0",
                "method": rpc_domain.METHOD_HELLO,
                "params": {"protocol_version": version},
                "id": 0,
            }

            channel, reply = await noise_domain.perform_initiator_handshake(
                init_transport, cipher, initial_payload=json.dumps(hello).encode()
            )

            assert expected in json.loads(reply)
            unknown = await _send_rpc(channel, "unknown", {})
            assert unknown["error"]["code"] == (
                jsonrpc_adapter.JSONRPC_METHOD_NOT_FOUND_CODE
            )
            await channel.close()
            await handler_task

        asyncio.run(_scenario())

    def test_should_refuse_unknown_device_id_before_opening_a_data_channel(
        self, caplog: pytest.LogCaptureFixture
    ) -> None:
        async def _scenario() -> None:
            keypair = crypto_adapter.X25519KeyPairGenerator().generate()
            repo = _InMemorySecretsRepo(
                credentials_domain.SecretsBundle(keypair=keypair),
            )
            secrets_service = credentials_domain.SecretsService(
                repository=repo,
                key_generator=crypto_adapter.X25519KeyPairGenerator(),
                clock=lambda: dt.datetime.now(tz=dt.UTC),
            )
            handler = _make_session_handler(secrets_service=secrets_service)
            signal = relay_domain.AppConnectSignal(
                session_id="sess-unknown",
                mailbox_id=keypair.mailbox_id,
                device_id="revoked-phone",
            )

            assert handler.admit(signal) is None
            assert "revoked-phone" not in caplog.text
            assert "sess-unknown" not in caplog.text
            assert keypair.mailbox_id not in caplog.text

        asyncio.run(_scenario())

    def test_should_refuse_pairing_without_the_active_challenge_id(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        now = dt.datetime(2026, 12, 11, 14, 0, tzinfo=dt.UTC)
        keypair = crypto_adapter.X25519KeyPairGenerator().generate()
        secrets_service = credentials_domain.SecretsService(
            repository=_InMemorySecretsRepo(
                credentials_domain.SecretsBundle(keypair=keypair),
            ),
            key_generator=crypto_adapter.X25519KeyPairGenerator(),
            clock=lambda: now,
        )
        pairing_service = pairing_domain.PairingService(
            secrets_service=secrets_service,
            token_store=pairing_file_store.FilePairingTokenStore(
                tmp_path / "pairing_token.json",
            ),
            clock=lambda: now,
            random_bytes=pairing_file_store.SecretsRandomBytesGenerator(),
            relay_resolver=lambda: relay_domain.RelayConfig("wss://relay.example.com"),
        )
        handler = _make_session_handler(
            secrets_service=secrets_service,
            pairing_challenge_provider=pairing_service,
        )
        before_issue = handler.admit(
            relay_domain.AppConnectSignal(
                session_id="sess-early",
                mailbox_id=keypair.mailbox_id,
                challenge_id="AAECAwQFBgcICQoLDA0ODw",
            )
        )
        issued = pairing_service.create_pairing_session()

        anonymous = handler.admit(
            relay_domain.AppConnectSignal(
                session_id="sess-anonymous",
                mailbox_id=keypair.mailbox_id,
            )
        )
        guessed = handler.admit(
            relay_domain.AppConnectSignal(
                session_id="sess-guess",
                mailbox_id=keypair.mailbox_id,
                challenge_id=issued.token.challenge_id[:-1] + "é",
            )
        )
        as_device = handler.admit(
            relay_domain.AppConnectSignal(
                session_id="sess-device",
                mailbox_id=keypair.mailbox_id,
                device_id=issued.token.challenge_id,
            )
        )
        scanned = handler.admit(
            relay_domain.AppConnectSignal(
                session_id="sess-scanned",
                mailbox_id=keypair.mailbox_id,
                challenge_id=issued.token.challenge_id,
            )
        )

        assert (before_issue, anonymous, guessed, as_device) == (
            None,
            None,
            None,
            None,
        )
        assert scanned is not None

    def test_should_refuse_wrong_psk_during_handshake(self) -> None:
        async def _scenario() -> None:
            keypair = crypto_adapter.X25519KeyPairGenerator().generate()
            device = credentials_domain.PairedDevice(
                device_id="phone-1",
                name="Work Phone",
                shared_secret=bytes([0x11] * 32),
                preview_key=bytes([0x22] * 32),
                paired_at=dt.datetime(2026, 12, 11, 12, 0, tzinfo=dt.UTC),
            )
            repo = _InMemorySecretsRepo(
                credentials_domain.SecretsBundle(keypair=keypair, devices=(device,)),
            )
            secrets_service = credentials_domain.SecretsService(
                repository=repo,
                key_generator=crypto_adapter.X25519KeyPairGenerator(),
                clock=lambda: dt.datetime.now(tz=dt.UTC),
            )
            handler = _make_session_handler(secrets_service=secrets_service)
            init_transport, resp_transport = _make_channel_pair()
            signal = relay_domain.AppConnectSignal(
                session_id="sess-bad-psk",
                mailbox_id=keypair.mailbox_id,
                device_id="phone-1",
            )
            handler_task = asyncio.create_task(
                _admitted(handler, signal)(resp_transport)
            )

            factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()
            wrong_cipher = factory.create(
                noise_domain.NoiseHandshakeConfig(
                    role=noise_domain.NoiseRole.INITIATOR,
                    psk=bytes([0x99] * 32),
                    remote_static_public_key=keypair.public_key,
                ),
            )
            with pytest.raises(noise_domain.NoiseHandshakeFailedError):
                await noise_domain.perform_initiator_handshake(
                    init_transport,
                    wrong_cipher,
                )
            await handler_task
            assert resp_transport.closed is True

        asyncio.run(_scenario())

    def test_should_pair_burn_secret_and_allow_device_secret_reconnect(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            now = dt.datetime(2026, 12, 11, 14, 0, tzinfo=dt.UTC)
            keypair = crypto_adapter.X25519KeyPairGenerator().generate()
            repo = _InMemorySecretsRepo(
                credentials_domain.SecretsBundle(keypair=keypair),
            )
            secrets_service = credentials_domain.SecretsService(
                repository=repo,
                key_generator=crypto_adapter.X25519KeyPairGenerator(),
                clock=lambda: now,
            )
            token_store = pairing_file_store.FilePairingTokenStore(
                tmp_path / "pairing_token.json",
            )
            pairing_service = pairing_domain.PairingService(
                secrets_service=secrets_service,
                token_store=token_store,
                clock=lambda: now,
                random_bytes=pairing_file_store.SecretsRandomBytesGenerator(),
                relay_resolver=lambda: relay_domain.RelayConfig(
                    "wss://relay.example.com"
                ),
            )
            issued = pairing_service.create_pairing_session()
            handler = _make_session_handler(
                secrets_service=secrets_service,
                pairing_challenge_provider=pairing_service,
            )

            init_transport, resp_transport = _make_channel_pair()
            pair_signal = relay_domain.AppConnectSignal(
                session_id="sess-pair-1",
                mailbox_id=keypair.mailbox_id,
                challenge_id=issued.token.challenge_id,
            )
            handler_task = asyncio.create_task(
                _admitted(handler, pair_signal)(resp_transport)
            )

            factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()
            init_cipher = factory.create(
                noise_domain.NoiseHandshakeConfig(
                    role=noise_domain.NoiseRole.INITIATOR,
                    psk=issued.payload.pairing_secret,
                    remote_static_public_key=issued.payload.public_key,
                ),
            )
            init_ch, _ = await noise_domain.perform_initiator_handshake(
                init_transport,
                init_cipher,
            )
            hello_reply = await _send_rpc(
                init_ch,
                rpc_domain.METHOD_HELLO,
                {"protocol_version": rpc_domain.PROTOCOL_VERSION},
                request_id=1,
            )
            assert (
                hello_reply["result"]["protocol_version"] == rpc_domain.PROTOCOL_VERSION
            )

            denied = await _send_rpc(
                init_ch,
                "read_inbox",
                {"through_id": 1},
                request_id=5,
            )
            assert denied["error"]["code"] == jsonrpc_adapter.ERROR_CODE_UNAUTHORIZED
            assert denied["error"]["data"]["reason"] == "unauthorized"
            pair_reply = await _send_rpc(
                init_ch,
                rpc_domain.METHOD_PAIR,
                {"device_name": "Jeph's iPhone 16 Pro 📱"},
                request_id=2,
            )
            device_id = pair_reply["result"]["device_id"]
            device_secret = base64.urlsafe_b64decode(
                pair_reply["result"]["device_secret"],
            )
            preview_key = base64.urlsafe_b64decode(pair_reply["result"]["preview_key"])
            assert len(device_secret) == credentials_domain.KEY_BYTE_LENGTH
            assert len(preview_key) == credentials_domain.KEY_BYTE_LENGTH

            second_pair = await _send_rpc(
                init_ch,
                rpc_domain.METHOD_PAIR,
                {"device_name": "Duplicate Attempt"},
                request_id=3,
            )
            assert (
                second_pair["error"]["code"]
                == jsonrpc_adapter.ERROR_CODE_PAIRING_UNAVAILABLE
            )

            await init_ch.close()
            await handler_task

            replay = handler.admit(
                relay_domain.AppConnectSignal(
                    session_id="sess-pair-replay",
                    mailbox_id=keypair.mailbox_id,
                    challenge_id=issued.token.challenge_id,
                )
            )
            assert replay is None

            device_init, device_resp = _make_channel_pair()
            device_signal = relay_domain.AppConnectSignal(
                session_id="sess-device-1",
                mailbox_id=keypair.mailbox_id,
                device_id=device_id,
            )
            device_task = asyncio.create_task(
                _admitted(handler, device_signal)(device_resp)
            )
            device_cipher = factory.create(
                noise_domain.NoiseHandshakeConfig(
                    role=noise_domain.NoiseRole.INITIATOR,
                    psk=device_secret,
                    remote_static_public_key=keypair.public_key,
                ),
            )
            device_ch, _ = await noise_domain.perform_initiator_handshake(
                device_init,
                device_cipher,
            )
            device_hello = await _send_rpc(
                device_ch,
                rpc_domain.METHOD_HELLO,
                {"protocol_version": rpc_domain.PROTOCOL_VERSION},
                request_id=4,
            )
            assert (
                device_hello["result"]["protocol_version"]
                == rpc_domain.PROTOCOL_VERSION
            )

            await device_ch.close()
            await device_task

        asyncio.run(_scenario())

    def test_should_forbid_paired_device_from_calling_pair_even_with_active_code(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            now = dt.datetime(2026, 12, 11, 14, 0, tzinfo=dt.UTC)
            keypair = crypto_adapter.X25519KeyPairGenerator().generate()
            device_psk = bytes([0x33] * 32)
            existing_device = credentials_domain.PairedDevice(
                device_id="phone-existing",
                name="Existing Phone",
                shared_secret=device_psk,
                preview_key=bytes([0x44] * 32),
                paired_at=now,
            )
            repo = _InMemorySecretsRepo(
                credentials_domain.SecretsBundle(
                    keypair=keypair,
                    devices=(existing_device,),
                ),
            )
            secrets_service = credentials_domain.SecretsService(
                repository=repo,
                key_generator=crypto_adapter.X25519KeyPairGenerator(),
                clock=lambda: now,
            )
            token_store = pairing_file_store.FilePairingTokenStore(
                tmp_path / "pairing_token.json",
            )
            pairing_service = pairing_domain.PairingService(
                secrets_service=secrets_service,
                token_store=token_store,
                clock=lambda: now,
                random_bytes=pairing_file_store.SecretsRandomBytesGenerator(),
                relay_resolver=lambda: relay_domain.RelayConfig(
                    "wss://relay.example.com"
                ),
            )
            active = pairing_service.create_pairing_session()
            handler = _make_session_handler(
                secrets_service=secrets_service,
                pairing_challenge_provider=pairing_service,
            )

            init_transport, resp_transport = _make_channel_pair()
            signal = relay_domain.AppConnectSignal(
                session_id="sess-paired-abuse",
                mailbox_id=keypair.mailbox_id,
                device_id="phone-existing",
            )
            handler_task = asyncio.create_task(
                _admitted(handler, signal)(resp_transport)
            )
            factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()
            init_cipher = factory.create(
                noise_domain.NoiseHandshakeConfig(
                    role=noise_domain.NoiseRole.INITIATOR,
                    psk=device_psk,
                    remote_static_public_key=keypair.public_key,
                ),
            )
            init_ch, _ = await noise_domain.perform_initiator_handshake(
                init_transport,
                init_cipher,
            )
            pair_reply = await _send_rpc(
                init_ch,
                rpc_domain.METHOD_PAIR,
                {"device_name": "Rogue Second Phone"},
                request_id=1,
            )
            assert (
                pair_reply["error"]["code"]
                == jsonrpc_adapter.ERROR_CODE_PAIRING_UNAVAILABLE
            )
            assert pairing_service.active_token() == active.token
            assert len(secrets_service.list_devices()) == 1

            await init_ch.close()
            await handler_task

        asyncio.run(_scenario())

    def test_should_keep_token_after_bad_psk_and_refuse_revoked_device(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        async def _scenario() -> None:
            now = dt.datetime(2026, 12, 11, 14, 0, tzinfo=dt.UTC)
            keypair = crypto_adapter.X25519KeyPairGenerator().generate()
            repo = _InMemorySecretsRepo(
                credentials_domain.SecretsBundle(keypair=keypair),
            )
            secrets_service = credentials_domain.SecretsService(
                repository=repo,
                key_generator=crypto_adapter.X25519KeyPairGenerator(),
                clock=lambda: now,
            )
            token_store = pairing_file_store.FilePairingTokenStore(
                tmp_path / "pairing_token.json",
            )
            pairing_service = pairing_domain.PairingService(
                secrets_service=secrets_service,
                token_store=token_store,
                clock=lambda: now,
                random_bytes=pairing_file_store.SecretsRandomBytesGenerator(),
                relay_resolver=lambda: relay_domain.RelayConfig(
                    "wss://relay.example.com"
                ),
            )
            issued = pairing_service.create_pairing_session()
            handler = _make_session_handler(
                secrets_service=secrets_service,
                pairing_challenge_provider=pairing_service,
            )
            factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()

            bad_init, bad_resp = _make_channel_pair()
            bad_signal = relay_domain.AppConnectSignal(
                session_id="sess-wrong-psk",
                mailbox_id=keypair.mailbox_id,
                challenge_id=issued.token.challenge_id,
            )
            bad_task = asyncio.create_task(_admitted(handler, bad_signal)(bad_resp))
            wrong_cipher = factory.create(
                noise_domain.NoiseHandshakeConfig(
                    role=noise_domain.NoiseRole.INITIATOR,
                    psk=bytes([0xEE] * 32),
                    remote_static_public_key=keypair.public_key,
                ),
            )
            with pytest.raises(noise_domain.NoiseHandshakeFailedError):
                await noise_domain.perform_initiator_handshake(bad_init, wrong_cipher)
            await bad_task

            assert pairing_service.active_token() == issued.token

            good_init, good_resp = _make_channel_pair()
            good_signal = relay_domain.AppConnectSignal(
                session_id="sess-good-pair",
                mailbox_id=keypair.mailbox_id,
                challenge_id=issued.token.challenge_id,
            )
            good_task = asyncio.create_task(_admitted(handler, good_signal)(good_resp))
            good_cipher = factory.create(
                noise_domain.NoiseHandshakeConfig(
                    role=noise_domain.NoiseRole.INITIATOR,
                    psk=issued.payload.pairing_secret,
                    remote_static_public_key=keypair.public_key,
                ),
            )
            good_ch, _ = await noise_domain.perform_initiator_handshake(
                good_init,
                good_cipher,
            )
            pair_reply = await _send_rpc(
                good_ch,
                rpc_domain.METHOD_PAIR,
                {"device_name": "Pixel 9"},
            )
            paired_id = pair_reply["result"]["device_id"]
            await good_ch.close()
            await good_task

            pairing_service.revoke_device("Pixel 9")

            revoked = handler.admit(
                relay_domain.AppConnectSignal(
                    session_id="sess-revoked",
                    mailbox_id=keypair.mailbox_id,
                    device_id=paired_id,
                )
            )
            assert revoked is None

        asyncio.run(_scenario())
