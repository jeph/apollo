from __future__ import annotations

import httpx
import pytest

from apollo_dev.stack import compose_adapter, domain, relay_http_adapter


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
