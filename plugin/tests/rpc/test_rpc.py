from __future__ import annotations

import asyncio
import base64
import datetime as dt
import json
import pathlib
from typing import TYPE_CHECKING, Any

import jsonrpcclient
import pytest

from apollo_plugin.credentials import crypto_adapter
from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.noise import noiseprotocol_adapter
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import (
    jsonrpc_adapter,
    schema_export,
    session_handler,
    wire_models,
)

if TYPE_CHECKING:
    from collections.abc import Callable

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[3]
_COMMITTED_SCHEMA_PATH = _REPO_ROOT / schema_export.DEFAULT_SCHEMA_RELATIVE_PATH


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
    (init_ch, _), (resp_ch, _) = await asyncio.gather(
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


def _make_session_handler(
    *,
    secrets_service: credentials_domain.SecretsService,
    pairing_psk_resolver: Callable[[], bytes | None] | None = None,
) -> session_handler.NoiseRpcSessionHandler:
    rpc_service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
    rpc_server = jsonrpc_adapter.JsonRpcNoiseServer(
        jsonrpc_adapter.build_rpc_methods(rpc_service),
    )
    return session_handler.NoiseRpcSessionHandler(
        secrets_provider=secrets_service,
        cipher_factory=noiseprotocol_adapter.NoiseProtocolCipherFactory(),
        rpc_server=rpc_server,
        pairing_psk_resolver=pairing_psk_resolver,
    )


class TestCoreRpcService:
    def test_should_accept_supported_protocol_version_and_return_negotiated_info(
        self,
    ) -> None:
        service = rpc_domain.CoreRpcService(
            plugin_version="0.1.0",
            min_protocol_version=1,
            max_protocol_version=2,
        )

        actual = service.handle_hello(rpc_domain.HelloRequest(protocol_version=2))

        assert actual == rpc_domain.HelloResponse(
            protocol_version=2,
            plugin_version="0.1.0",
            min_protocol_version=1,
            max_protocol_version=2,
        )

    def test_should_reject_protocol_version_outside_supported_range(self) -> None:
        service = rpc_domain.CoreRpcService(
            plugin_version="0.1.0",
            min_protocol_version=1,
            max_protocol_version=1,
        )

        with pytest.raises(rpc_domain.UnsupportedProtocolVersionError) as exc_info:
            service.handle_hello(rpc_domain.HelloRequest(protocol_version=2))

        assert exc_info.value.requested_version == 2
        assert exc_info.value.min_version == 1
        assert exc_info.value.max_version == 1

    def test_should_reject_invalid_supported_protocol_version_range(self) -> None:
        with pytest.raises(ValueError, match="invalid supported protocol version"):
            rpc_domain.CoreRpcService(
                plugin_version="0.1.0",
                min_protocol_version=2,
                max_protocol_version=1,
            )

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
            pair_handler=pair_handler,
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
            pair_handler=_StubPairHandler(
                rpc_domain.PairResponse("id", "sec", "prev"),
            ),
        )

        with pytest.raises(rpc_domain.InvalidParamsError):
            asyncio.run(service.handle_pair(rpc_domain.PairRequest(bad_name)))


class TestWireSchemaExport:
    def test_should_export_all_wire_models_with_defaults_required(self) -> None:
        schema = schema_export.build_wire_schema()
        defs = schema["$defs"]

        assert set(defs.keys()) == {
            "HelloParams",
            "HelloResult",
            "PairParams",
            "PairResult",
            "RpcErrorData",
        }
        assert set(defs["RpcErrorData"]["required"]) == {
            "reason",
            "details",
            "min_protocol_version",
            "max_protocol_version",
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

    def test_should_match_committed_wire_schema_file(self) -> None:
        assert schema_export.check_wire_schema(_COMMITTED_SCHEMA_PATH) is True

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


class TestJsonRpcNoiseSession:
    def test_should_serve_hello_over_encrypted_noise_channel(self) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                jsonrpc_adapter.build_rpc_methods(service),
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
                    "min_protocol_version": rpc_domain.MIN_SUPPORTED_PROTOCOL_VERSION,
                    "max_protocol_version": rpc_domain.MAX_SUPPORTED_PROTOCOL_VERSION,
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
                pair_handler=_StubPairHandler(pair_response),
            )
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                jsonrpc_adapter.build_rpc_methods(service),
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

    def test_should_return_structured_error_for_unsupported_protocol_version(
        self,
    ) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                jsonrpc_adapter.build_rpc_methods(service),
            )
            server_task = asyncio.create_task(server.serve())

            reply = await _send_rpc(
                init_ch,
                rpc_domain.METHOD_HELLO,
                {"protocol_version": 99},
                request_id=7,
            )
            assert reply == {
                "jsonrpc": "2.0",
                "id": 7,
                "error": {
                    "code": jsonrpc_adapter.ERROR_CODE_UNSUPPORTED_PROTOCOL_VERSION,
                    "message": "Unsupported protocol version",
                    "data": {
                        "reason": wire_models.REASON_UNSUPPORTED_PROTOCOL_VERSION,
                        "details": (
                            "protocol version 99 is not supported; "
                            "supported range is 1..1"
                        ),
                        "min_protocol_version": 1,
                        "max_protocol_version": 1,
                    },
                },
            }

            await init_ch.close()
            await server_task

        asyncio.run(_scenario())

    def test_should_return_invalid_params_for_wrong_field_type(self) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                jsonrpc_adapter.build_rpc_methods(service),
            )
            server_task = asyncio.create_task(server.serve())

            reply = await _send_rpc(
                init_ch,
                rpc_domain.METHOD_HELLO,
                {"protocol_version": "1"},
                request_id=1,
            )
            assert reply["error"]["code"] == jsonrpc_adapter.JSONRPC_INVALID_PARAMS_CODE

            await init_ch.close()
            await server_task

        asyncio.run(_scenario())

    def test_should_return_method_not_found_for_unknown_method(self) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch = await _open_noise_pair()
            service = rpc_domain.CoreRpcService(plugin_version="0.1.0")
            server = jsonrpc_adapter.JsonRpcNoiseSession(
                resp_ch,
                jsonrpc_adapter.build_rpc_methods(service),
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
                jsonrpc_adapter.build_rpc_methods(service),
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
                jsonrpc_adapter.build_rpc_methods(service),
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
                jsonrpc_adapter.build_rpc_methods(service),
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


class TestNoiseRpcSessionHandler:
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
            handler_task = asyncio.create_task(handler(signal, resp_transport))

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

    def test_should_refuse_unknown_device_id_before_handshake(self) -> None:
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
            init_transport, resp_transport = _make_channel_pair()
            signal = relay_domain.AppConnectSignal(
                session_id="sess-unknown",
                mailbox_id=keypair.mailbox_id,
                device_id="revoked-phone",
            )

            await handler(signal, resp_transport)

            assert resp_transport.closed is True
            assert await init_transport.recv_bytes() is None

        asyncio.run(_scenario())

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
            handler_task = asyncio.create_task(handler(signal, resp_transport))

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

    def test_should_accept_pairing_connection_via_pairing_psk_resolver(self) -> None:
        async def _scenario() -> None:
            keypair = crypto_adapter.X25519KeyPairGenerator().generate()
            pairing_psk = bytes([0x5A] * 32)
            repo = _InMemorySecretsRepo(
                credentials_domain.SecretsBundle(keypair=keypair),
            )
            secrets_service = credentials_domain.SecretsService(
                repository=repo,
                key_generator=crypto_adapter.X25519KeyPairGenerator(),
                clock=lambda: dt.datetime.now(tz=dt.UTC),
            )
            handler = _make_session_handler(
                secrets_service=secrets_service,
                pairing_psk_resolver=lambda: pairing_psk,
            )
            init_transport, resp_transport = _make_channel_pair()
            signal = relay_domain.AppConnectSignal(
                session_id="sess-pair",
                mailbox_id=keypair.mailbox_id,
                device_id=None,
            )
            handler_task = asyncio.create_task(handler(signal, resp_transport))

            factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()
            init_cipher = factory.create(
                noise_domain.NoiseHandshakeConfig(
                    role=noise_domain.NoiseRole.INITIATOR,
                    psk=pairing_psk,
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

        asyncio.run(_scenario())
