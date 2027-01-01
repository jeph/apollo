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


class TestWithoutCandidates:
    def test_should_leave_the_first_connection_check_to_the_client(self) -> None:
        offer = (
            "a=ice-ufrag:abcd\r\n"
            "a=candidate:1 1 udp 21 0a1b.local 50000 typ host\r\n"
            "a=candidate:2 1 udp 21 10.0.2.16 50001 typ host\r\n"
            "a=end-of-candidates\r\n"
        )

        assert sdp.without_candidates(offer) == "a=ice-ufrag:abcd\r\n"


class TestWithoutIdleSenders:
    def test_should_name_a_sender_only_for_media_that_is_sent(self) -> None:
        session = "v=0\r\na=msid-semantic:WMS *\r\n"
        sound = "m=audio 9 RTP\r\na=sendrecv\r\na=msid:a b\r\na=ssrc:1 cname:c\r\n"
        video = "m=video 9 RTP\r\na=recvonly\r\na=msid:a d\r\n"
        senders = "a=ssrc:2 cname:c\r\na=ssrc-group:FID 2 3\r\n"

        actual = sdp.without_idle_senders(session + sound + video + senders)

        assert actual == session + sound + "m=video 9 RTP\r\na=recvonly\r\n"
