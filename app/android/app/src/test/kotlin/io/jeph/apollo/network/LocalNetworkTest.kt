package io.jeph.apollo.network

import java.net.InetAddress
import java.net.UnknownHostException
import org.junit.Assert.assertEquals
import org.junit.Test

class LocalNetworkTest {
    private val homeWifi = listOf(subnet("192.168.1.23", 24), subnet("2001:db8:1:2::23", 64))
    private val tailscale = listOf(subnet("100.101.102.103", 32), subnet("fd7a:115c:a1e0::5", 128))

    @Test
    fun shouldCountAddressesInASubnetOfTheDevice() = assertEquals(
        mapOf(
            "192.168.1.1" to true,
            "192.168.1.255" to true,
            "2001:db8:1:2::1" to true,
            "192.168.2.1" to false,
            "10.0.0.1" to false,
            "2001:db8:1:3::1" to false,
            "203.0.113.7" to false
        ),
        listOf(
            "192.168.1.1",
            "192.168.1.255",
            "2001:db8:1:2::1",
            "192.168.2.1",
            "10.0.0.1",
            "2001:db8:1:3::1",
            "203.0.113.7"
        ).associateWith { isOnLocalNetwork(it, homeWifi) }
    )

    @Test
    fun shouldCompareOnlyTheBitsOfTheSubnet() {
        val narrow = listOf(subnet("10.1.2.130", 25))

        assertEquals(true, isOnLocalNetwork("10.1.2.129", narrow))
        assertEquals(false, isOnLocalNetwork("10.1.2.127", narrow))
    }

    @Test
    fun shouldNotCountOtherDevicesInAVpn() {
        assertEquals(false, isOnLocalNetwork("100.101.102.104", homeWifi + tailscale))
        assertEquals(false, isOnLocalNetwork("fd7a:115c:a1e0::6", homeWifi + tailscale))
    }

    @Test
    fun shouldCountANameThatLeadsToTheLocalNetwork() {
        val addresses = arrayOf(address("203.0.113.7"), address("192.168.1.9"))

        assertEquals(true, isOnLocalNetwork("relay.example.com", homeWifi) { addresses })
    }

    @Test
    fun shouldCountLocalNamesWithoutLookingThemUp() {
        for (name in listOf("hermes.local", "Hermes.LOCAL", "hermes.local.")) {
            assertEquals(name, true, isOnLocalNetwork(name, homeWifi) { error("looked up $it") })
        }
    }

    @Test
    fun shouldNotCountANameThatDoesNotExist() = assertEquals(
        false,
        isOnLocalNetwork("gone.example.com", homeWifi) { throw UnknownHostException(it) }
    )
}

private fun address(text: String): InetAddress = InetAddress.getByName(text)

private fun subnet(text: String, prefixLength: Int) = Subnet(address(text), prefixLength)
