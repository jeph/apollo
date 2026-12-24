from __future__ import annotations

import contextlib
import itertools
import json
import socket

import httpx
import pytest

from apollo_dev.stack import (
    compose_adapter,
    domain,
    media_ports_adapter,
    relay_http_adapter,
)


class TestComposeOutputParsers:
    def test_should_parse_ipv4_and_ipv6_port_mappings(self) -> None:
        assert compose_adapter.parse_port_mapping("127.0.0.1:32779\n") == (
            domain.HostPort(host="127.0.0.1", port=32779)
        )
        assert compose_adapter.parse_port_mapping("[::1]:40001\n0.0.0.0:40001\n") == (
            domain.HostPort(host="::1", port=40001)
        )

    @pytest.mark.parametrize(
        "bad_output",
        [
            "",
            "   \n",
            "no-colon",
            ":8080",
            "127.0.0.1:abc",
            "127.0.0.1:0",
            "127.0.0.1:70000",
        ],
    )
    def test_should_reject_invalid_port_mappings(self, bad_output: str) -> None:
        with pytest.raises(domain.EndpointResolutionError):
            compose_adapter.parse_port_mapping(bad_output)

    def test_should_parse_ndjson_compose_ps_output(self) -> None:
        raw = (
            '{"Service":"relay","Name":"apollo-t-relay-1","State":"running",'
            '"Health":"healthy","Extra":true}\n'
            '{"Service":"hermes","Name":"apollo-t-hermes-1","State":"running"}\n'
        )
        expected = (
            domain.ServiceStatus(
                service="relay",
                name="apollo-t-relay-1",
                state="running",
                health="healthy",
            ),
            domain.ServiceStatus(
                service="hermes",
                name="apollo-t-hermes-1",
                state="running",
                health="",
            ),
        )

        assert compose_adapter.parse_compose_ps_output(raw) == expected

    def test_should_parse_json_array_compose_ps_output(self) -> None:
        raw = (
            '[{"Service":"fake-llm","Name":"apollo-t-fake-llm-1",'
            '"State":"running","Health":"healthy"}]'
        )
        expected = (
            domain.ServiceStatus(
                service="fake-llm",
                name="apollo-t-fake-llm-1",
                state="running",
                health="healthy",
            ),
        )

        assert compose_adapter.parse_compose_ps_output(raw) == expected

    def test_should_reject_malformed_compose_ps_output(self) -> None:
        with pytest.raises(domain.CommandFailedError):
            compose_adapter.parse_compose_ps_output("{not-json")
        with pytest.raises(domain.CommandFailedError):
            compose_adapter.parse_compose_ps_output('{"Service":"relay"}')

    def test_should_find_the_media_ports_of_the_fake_voice(self) -> None:
        def row(service: str, *published: tuple[int, str]) -> str:
            publishers = [
                {"URL": "127.0.0.1", "PublishedPort": port, "Protocol": protocol}
                for port, protocol in published
            ]
            identity = {"Service": service, "Name": service, "State": "running"}
            return json.dumps({**identity, "Publishers": publishers})

        raw = "\n".join(
            [
                row("relay", (32779, "tcp"), (41_000, "udp")),
                row("fake-voice", (0, "udp"), (40_121, "udp"), (40_120, "udp")),
            ]
        )

        assert compose_adapter.parse_media_ports(raw) == range(40_120, 40_122)
        assert compose_adapter.parse_media_ports(row("relay")) is None
        assert compose_adapter.parse_media_ports("") is None


class TestFreeMediaPorts:
    def test_should_give_another_range_when_a_port_is_taken(self) -> None:
        picker = media_ports_adapter.FreeMediaPorts()
        preferred = picker.pick("apollo-t3-test")
        with contextlib.closing(
            socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        ) as taken:
            taken.bind((domain.LOOPBACK, preferred[-1]))

            actual = picker.pick("apollo-t3-test")

        assert len(actual) == len(preferred)
        assert not set(actual) & set(preferred)

    def test_should_spread_stacks_that_start_at_once(self) -> None:
        picker = media_ports_adapter.FreeMediaPorts()

        ranges = [picker.pick(f"apollo-task-{name}") for name in "abcd"]

        assert not any(
            set(first) & set(second)
            for first, second in itertools.combinations(ranges, 2)
        )


class TestHttpRelayHealthChecker:
    def test_should_return_validated_relay_health(self) -> None:
        def handler(request: httpx.Request) -> httpx.Response:
            assert str(request.url) == "http://127.0.0.1:32779/health"
            return httpx.Response(
                200,
                json={"status": "ok", "service": "apollo-relay"},
            )

        with httpx.Client(transport=httpx.MockTransport(handler)) as client:
            checker = relay_http_adapter.HttpRelayHealthChecker(client)
            actual = checker.check_health("http://127.0.0.1:32779/")

        assert actual == domain.RelayHealth(status="ok", service="apollo-relay")

    def test_should_fail_when_relay_returns_unexpected_schema_or_status(self) -> None:
        def bad_schema(_: httpx.Request) -> httpx.Response:
            return httpx.Response(
                200,
                json={"status": "ok", "service": "apollo-relay", "extra": 1},
            )

        with httpx.Client(transport=httpx.MockTransport(bad_schema)) as client:
            checker = relay_http_adapter.HttpRelayHealthChecker(client)
            with pytest.raises(domain.HealthCheckError):
                checker.check_health("http://127.0.0.1:32779")

        def error_status(_: httpx.Request) -> httpx.Response:
            return httpx.Response(503, text="unavailable")

        with httpx.Client(transport=httpx.MockTransport(error_status)) as client:
            checker = relay_http_adapter.HttpRelayHealthChecker(client)
            with pytest.raises(domain.HealthCheckError):
                checker.check_health("http://127.0.0.1:32779")
