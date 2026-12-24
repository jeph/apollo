from __future__ import annotations

import ipaddress

from apollo_fake_voice.calls import sdp

ANSWER = (
    "c=IN IP4 172.18.0.2\r\n"
    "a=candidate:1 1 udp 21 172.18.0.2 40000 typ host\r\n"
    "a=candidate:2 1 udp 21 fd00::2 40000 typ host\r\n"
)


class TestAdvertise:
    def test_should_offer_the_bound_port_at_every_advertised_address(self) -> None:
        addresses = [
            ipaddress.ip_address("127.0.0.1"),
            ipaddress.ip_address("10.0.2.2"),
        ]

        actual = sdp.advertise(ANSWER, addresses)

        assert actual == (
            "c=IN IP4 127.0.0.1\r\n"
            "a=candidate:1 1 udp 21 127.0.0.1 40000 typ host\r\n"
            "a=candidate:1 1 udp 21 10.0.2.2 40000 typ host\r\n"
        )

    def test_should_keep_the_bound_addresses_without_any_configured(self) -> None:
        assert sdp.advertise(ANSWER, []) == ANSWER


class TestKeepReachableCandidates:
    def test_should_leave_hidden_browser_addresses_to_the_connection_checks(
        self,
    ) -> None:
        offer = (
            "a=candidate:1 1 udp 21 0a1b.local 50000 typ host\r\n"
            "a=candidate:2 1 udp 21 10.0.2.16 50001 typ host\r\n"
            "a=end-of-candidates\r\n"
        )

        actual = sdp.keep_reachable_candidates(offer)

        assert actual == "a=candidate:2 1 udp 21 10.0.2.16 50001 typ host\r\n"
