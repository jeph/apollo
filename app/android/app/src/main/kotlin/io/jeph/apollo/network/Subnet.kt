package io.jeph.apollo.network

import java.math.BigInteger
import java.net.InetAddress

internal class Subnet(private val address: InetAddress, private val prefixLength: Int) {
    operator fun contains(other: InetAddress): Boolean {
        val bits = address.address.size * Byte.SIZE_BITS
        if (other.address.size * Byte.SIZE_BITS != bits) return false
        return other.prefix(bits) == address.prefix(bits)
    }

    private fun InetAddress.prefix(bits: Int) =
        BigInteger(1, address).shiftRight(bits - prefixLength)
}
