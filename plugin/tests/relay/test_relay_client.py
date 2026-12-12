from __future__ import annotations

import asyncio
import datetime as dt
import json
from typing import TYPE_CHECKING

import pytest

from apollo_plugin.relay import control_rpc, domain, status_store, ws_adapter

if TYPE_CHECKING:
    import pathlib

UTC = dt.UTC


class FakeControlChannel:
    def __init__(
        self,
        incoming: list[domain.AppConnectSignal | Exception | None],
    ) -> None:
        self._queue: asyncio.Queue[domain.AppConnectSignal | Exception | None] = (
            asyncio.Queue()
        )
        for item in incoming:
            self._queue.put_nowait(item)
        self.closed = False

    def push(self, item: domain.AppConnectSignal | Exception | None) -> None:
        self._queue.put_nowait(item)

    async def recv_signal(self) -> domain.AppConnectSignal | None:
        item = await self._queue.get()
        if isinstance(item, Exception):
            raise item
        return item

    async def close(self) -> None:
        self.closed = True


class FakeDataChannel:
    def __init__(self, incoming: list[bytes | None] | None = None) -> None:
        self._queue: asyncio.Queue[bytes | None] = asyncio.Queue()
        for item in incoming or ():
            self._queue.put_nowait(item)
        self.sent_bytes: list[bytes] = []
        self.closed = False

    async def recv_bytes(self) -> bytes | None:
        return await self._queue.get()

    async def send_bytes(self, payload: bytes) -> None:
        self.sent_bytes.append(payload)

    async def close(self) -> None:
        self.closed = True


class FakeRelayTransport:
    def __init__(
        self,
        control_outcomes: list[FakeControlChannel | Exception],
        data_channels: dict[tuple[str, str], FakeDataChannel] | None = None,
    ) -> None:
        self._control_outcomes = list(control_outcomes)
        self._data_channels = data_channels or {}
        self.control_connections: list[tuple[str, str]] = []
        self.data_connections: list[tuple[str, str, str]] = []

    async def connect_control(
        self,
        relay_url: str,
        mailbox_id: str,
    ) -> FakeControlChannel:
        self.control_connections.append((relay_url, mailbox_id))
        if not self._control_outcomes:
            msg = "no more scripted control outcomes"
            raise domain.RelayTransportError(msg)
        outcome = self._control_outcomes.pop(0)
        if isinstance(outcome, Exception):
            raise outcome
        return outcome

    async def connect_data(
        self,
        relay_url: str,
        mailbox_id: str,
        session_id: str,
    ) -> FakeDataChannel:
        self.data_connections.append((relay_url, mailbox_id, session_id))
        key = (mailbox_id, session_id)
        if key in self._data_channels:
            return self._data_channels[key]
        return FakeDataChannel([None])


class RecordingStatusSink:
    def __init__(self, *, target_connected_count: int = 1) -> None:
        self.snapshots: list[domain.RelayStatusSnapshot] = []
        self._connected_count = 0
        self._target_connected_count = target_connected_count
        self.reached_target = asyncio.Event()

    def write_status(self, snapshot: domain.RelayStatusSnapshot) -> None:
        self.snapshots.append(snapshot)
        if snapshot.state == domain.ConnectionState.CONNECTED:
            self._connected_count += 1
            if self._connected_count >= self._target_connected_count:
                self.reached_target.set()


class TestRelayConfig:
    def test_should_normalize_relay_url_and_build_ws_endpoint_urls(self) -> None:
        config = domain.RelayConfig(relay_url="  wss://relay.example.com/  ")

        assert config.relay_url == "wss://relay.example.com"
        assert (
            ws_adapter.build_control_ws_url(config.relay_url, "mb-01")
            == "wss://relay.example.com/v1/plugin/control/mb-01"
        )
        assert (
            ws_adapter.build_data_ws_url(config.relay_url, "mb-01", "sess-99")
            == "wss://relay.example.com/v1/plugin/data/mb-01/sess-99"
        )

    @pytest.mark.parametrize(
        "bad_url",
        [
            "https://relay.example.com",
            "http://127.0.0.1:8080",
            "ws://relay.example.com?token=1",
            "ws://",
            "",
        ],
    )
    def test_should_reject_invalid_relay_url(self, bad_url: str) -> None:
        with pytest.raises(domain.RelayConfigError):
            domain.RelayConfig(relay_url=bad_url)

    def test_should_compute_capped_exponential_backoff_delays(self) -> None:
        config = domain.RelayConfig(
            relay_url="ws://127.0.0.1:8080",
            initial_backoff_seconds=0.5,
            max_backoff_seconds=3.0,
            backoff_multiplier=2.0,
        )

        delays = [config.backoff_delay_seconds(attempt) for attempt in (1, 2, 3, 4, 5)]

        assert delays == [0.5, 1.0, 2.0, 3.0, 3.0]


class TestControlMessageParser:
    def test_should_parse_app_connect_notification_with_device_id(self) -> None:
        raw = json.dumps(
            {
                "jsonrpc": "2.0",
                "method": "app_connect",
                "params": {
                    "session_id": "sess-1",
                    "mailbox_id": "mb-1",
                    "device_id": "dev-1",
                },
            }
        )

        actual = control_rpc.parse_control_message(raw)

        assert actual == domain.AppConnectSignal(
            session_id="sess-1",
            mailbox_id="mb-1",
            device_id="dev-1",
        )

    def test_should_parse_app_connect_notification_without_device_id(self) -> None:
        raw = json.dumps(
            {
                "jsonrpc": "2.0",
                "method": "app_connect",
                "params": {
                    "session_id": "sess-2",
                    "mailbox_id": "mb-1",
                    "device_id": None,
                },
            }
        )

        actual = control_rpc.parse_control_message(raw)

        assert actual == domain.AppConnectSignal(
            session_id="sess-2",
            mailbox_id="mb-1",
            device_id=None,
        )

    def test_should_ignore_non_app_connect_jsonrpc_messages(self) -> None:
        ping_reply = json.dumps({"jsonrpc": "2.0", "id": 1, "result": {"ok": True}})
        other_notif = json.dumps({"jsonrpc": "2.0", "method": "other_event"})

        assert control_rpc.parse_control_message(ping_reply) is None
        assert control_rpc.parse_control_message(other_notif) is None

    @pytest.mark.parametrize(
        "invalid_raw",
        [
            "{not json",
            "[]",
            json.dumps({"jsonrpc": "1.0", "method": "app_connect"}),
            json.dumps({"jsonrpc": "2.0", "method": "app_connect", "params": {}}),
        ],
    )
    def test_should_reject_malformed_control_message(self, invalid_raw: str) -> None:
        with pytest.raises(control_rpc.ControlProtocolError):
            control_rpc.parse_control_message(invalid_raw)


class TestRelayClient:
    def test_should_reconnect_with_exponential_backoff_after_failures(self) -> None:
        async def run() -> None:
            config = domain.RelayConfig(
                relay_url="ws://relay.test:8080",
                initial_backoff_seconds=0.5,
                max_backoff_seconds=4.0,
                backoff_multiplier=2.0,
            )
            first_ctrl = FakeControlChannel(
                [domain.RelayConnectionReplacedError("replaced")]
            )
            second_ctrl = FakeControlChannel([])
            transport = FakeRelayTransport(
                control_outcomes=[
                    domain.RelayTransportError("dial refused"),
                    domain.RelayTransportError("still refused"),
                    first_ctrl,
                    second_ctrl,
                ],
            )
            recorded_delays: list[float] = []

            async def fake_sleep(delay: float) -> None:
                recorded_delays.append(delay)
                await asyncio.sleep(0)

            sink = RecordingStatusSink(target_connected_count=2)
            fixed_now = dt.datetime(2026, 12, 11, 18, 0, tzinfo=UTC)
            client = domain.RelayClient(
                config=config,
                mailbox_id="mb-backoff",
                transport=transport,
                session_handler=domain.drain_data_session,
                runtime=domain.RelayRuntime(
                    status_sink=sink,
                    clock=lambda: fixed_now,
                    sleep=fake_sleep,
                    pid=12345,
                ),
            )

            client.start()
            await asyncio.wait_for(sink.reached_target.wait(), timeout=2.0)

            assert recorded_delays == [0.5, 1.0, 0.5]
            assert len(transport.control_connections) == 4
            assert client.status().state == domain.ConnectionState.CONNECTED

            await client.stop()
            assert client.status().state == domain.ConnectionState.DISCONNECTED
            assert second_ctrl.closed is True

        asyncio.run(run())

    def test_should_spawn_data_channel_for_matching_mailbox_and_ignore_mismatched(
        self,
    ) -> None:
        async def run() -> None:
            config = domain.RelayConfig(relay_url="ws://relay.test:8080")
            mailbox_id = "mb-alpha"
            data_channel = FakeDataChannel([b"\x01\x02hello", None])
            control_channel = FakeControlChannel([])
            transport = FakeRelayTransport(
                control_outcomes=[control_channel],
                data_channels={(mailbox_id, "sess-42"): data_channel},
            )

            handled_signals: list[domain.AppConnectSignal] = []
            received_payloads: list[bytes] = []
            session_done = asyncio.Event()

            async def handle_session(
                signal: domain.AppConnectSignal,
                channel: domain.DataChannel,
            ) -> None:
                handled_signals.append(signal)
                frame = await channel.recv_bytes()
                if frame is not None:
                    received_payloads.append(frame)
                    await channel.send_bytes(b"reply:" + frame)
                session_done.set()

            sink = RecordingStatusSink(target_connected_count=1)
            fixed_now = dt.datetime(2026, 12, 11, 18, 0, tzinfo=UTC)
            client = domain.RelayClient(
                config=config,
                mailbox_id=mailbox_id,
                transport=transport,
                session_handler=handle_session,
                runtime=domain.RelayRuntime(
                    status_sink=sink,
                    clock=lambda: fixed_now,
                    sleep=asyncio.sleep,
                    pid=12345,
                ),
            )

            client.start()
            await asyncio.wait_for(sink.reached_target.wait(), timeout=2.0)

            control_channel.push(
                domain.AppConnectSignal(
                    session_id="wrong-mb-sess",
                    mailbox_id="other-mailbox",
                    device_id=None,
                )
            )
            control_channel.push(
                domain.AppConnectSignal(
                    session_id="sess-42",
                    mailbox_id=mailbox_id,
                    device_id="iphone-1",
                )
            )

            await asyncio.wait_for(session_done.wait(), timeout=2.0)
            await asyncio.sleep(0.01)

            assert handled_signals == [
                domain.AppConnectSignal(
                    session_id="sess-42",
                    mailbox_id=mailbox_id,
                    device_id="iphone-1",
                )
            ]
            assert transport.data_connections == [
                ("ws://relay.test:8080", mailbox_id, "sess-42")
            ]
            assert received_payloads == [b"\x01\x02hello"]
            assert data_channel.sent_bytes == [b"reply:\x01\x02hello"]
            assert data_channel.closed is True
            assert client.active_session_ids() == frozenset()

            await client.stop()

        asyncio.run(run())


class TestFileStatusStore:
    def test_should_write_and_read_live_status_snapshot(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        store = status_store.FileStatusStore(
            tmp_path / "relay_status.json",
            is_pid_alive=lambda pid: pid == 999,
        )
        snapshot = domain.RelayStatusSnapshot(
            state=domain.ConnectionState.CONNECTED,
            relay_url="ws://relay:8080",
            mailbox_id="mb-live",
            active_sessions=2,
            reconnect_attempts=0,
            pid=999,
            updated_at=dt.datetime(2026, 12, 11, 20, 0, tzinfo=UTC),
            connected_at=dt.datetime(2026, 12, 11, 19, 55, tzinfo=UTC),
        )

        store.write_status(snapshot)
        loaded, alive = store.read_status()

        assert alive is True
        assert loaded == snapshot

    def test_should_mark_stale_connected_snapshot_disconnected_when_pid_is_dead(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        store = status_store.FileStatusStore(
            tmp_path / "relay_status.json",
            is_pid_alive=lambda _pid: False,
        )
        snapshot = domain.RelayStatusSnapshot(
            state=domain.ConnectionState.CONNECTED,
            relay_url="ws://relay:8080",
            mailbox_id="mb-stale",
            active_sessions=3,
            reconnect_attempts=0,
            pid=99999,
            updated_at=dt.datetime(2026, 12, 11, 20, 0, tzinfo=UTC),
            connected_at=dt.datetime(2026, 12, 11, 19, 55, tzinfo=UTC),
        )

        store.write_status(snapshot)
        loaded, alive = store.read_status()

        assert alive is False
        assert loaded is not None
        assert loaded.state == domain.ConnectionState.DISCONNECTED
        assert loaded.active_sessions == 0
        assert loaded.connected_at is None
