from __future__ import annotations

import ipaddress

import pytest

from apollo_fake_voice import config


class TestLoadConfig:
    def test_should_read_every_setting(self) -> None:
        actual = config.load_config(
            {
                "FAKE_VOICE_HOST": "192.0.2.1",
                "FAKE_VOICE_PORT": "8100",
                "FAKE_VOICE_ADVERTISED_ADDRESSES": "127.0.0.1, 10.0.2.2",
                "FAKE_VOICE_MEDIA_PORTS": "40000-40019",
            }
        )

        assert actual == config.ServerConfig(
            host="192.0.2.1",
            port=8100,
            advertised_addresses=(
                ipaddress.ip_address("127.0.0.1"),
                ipaddress.ip_address("10.0.2.2"),
            ),
            media_ports=range(40_000, 40_020),
        )

    @pytest.mark.parametrize("ports", ["0-5", "40019-40000", "65530-65536", "many"])
    def test_should_reject_an_impossible_port_range(self, ports: str) -> None:
        with pytest.raises(ValueError, match=r"port range|invalid literal"):
            config.load_config({"FAKE_VOICE_MEDIA_PORTS": ports})
