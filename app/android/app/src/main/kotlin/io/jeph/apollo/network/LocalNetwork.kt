package io.jeph.apollo.network

import java.net.InetAddress
import java.net.NetworkInterface
import java.net.UnknownHostException

/**
 * Whether Android counts [host] as part of a network this device is on. That excludes addresses
 * behind a router and those of a VPN, even private ones.
 */
internal fun isOnLocalNetwork(
    host: String,
    subnets: List<Subnet> = deviceSubnets(),
    resolve: (String) -> Array<InetAddress> = InetAddress::getAllByName
): Boolean {
    // Android doesn't even look these up without the permission.
    if (host.removeSuffix(".").endsWith(".local", ignoreCase = true)) return true
    val addresses = try {
        resolve(host)
    } catch (_: UnknownHostException) {
        emptyArray()
    }
    return addresses.any { address -> subnets.any { address in it } }
}

private fun deviceSubnets() = NetworkInterface.getNetworkInterfaces().toList()
    .filter { !it.isLoopback }
    .flatMap { it.interfaceAddresses }
    .map { Subnet(it.address, it.networkPrefixLength.toInt()) }
