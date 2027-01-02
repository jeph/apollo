package io.jeph.apollo.control

private const val IPV4_BYTES = 4
private const val IPV6_GROUPS = 8

/** Keeps user info in [host], where it isn't valid. */
internal class WebAddress(val host: String, private val port: String, val path: String) {
    val isValid get() = (host.isName() || host.isIpv4() || host.isIpv6()) && port.isPort()
}

internal fun String.webAddress(): WebAddress? {
    if (!startsWith("//")) return null
    val authority = drop(2).takeWhile { it != '/' && it != '?' }
    val host =
        if (authority.startsWith('[')) {
            authority.take(authority.indexOf(']') + 1)
        } else {
            authority.substringBefore(':')
        }
    return WebAddress(host, authority.drop(host.length), drop(2 + authority.length))
}

internal fun Char.isAsciiLetterOrDigit() = isAsciiLetter() || this in '0'..'9'

private fun Char.isAsciiLetter() = this in 'a'..'z' || this in 'A'..'Z'

private fun String.isPort(): Boolean {
    val digits = drop(1)
    return isEmpty() || this == ":" ||
        (startsWith(':') && digits.isNumber() && digits.toIntOrNull() != null)
}

private fun String.isNumber() = all { it in '0'..'9' }

private fun String.isName(): Boolean {
    val labels = removeSuffix(".").split('.')
    return labels.all { it.isLabel() } &&
        (labels.size == 1 || labels.last().first().isAsciiLetter())
}

private fun String.isLabel() = isNotEmpty() && first() != '-' && last() != '-' &&
    all { it.isAsciiLetterOrDigit() || it == '-' }

private fun String.isIpv4(): Boolean {
    val bytes = split('.')
    return bytes.size == IPV4_BYTES && bytes.all { it.isNumber() && it.toUByteOrNull() != null }
}

private fun String.isIpv6(): Boolean {
    if (!startsWith('[') || !endsWith(']')) return false
    val halves = drop(1).dropLast(1).split("::")
    val counts = halves.mapIndexed { index, half -> half.countGroups(index == halves.lastIndex) }
    val count = counts.filterNotNull().sum()
    return null !in counts && when (halves.size) {
        1 -> count == IPV6_GROUPS
        2 -> count < IPV6_GROUPS
        else -> false
    }
}

/** Only the end of an address can be written like IPv4, which takes the place of two groups. */
private fun String.countGroups(isLast: Boolean): Int? {
    if (isEmpty()) return 0
    val groups = split(':')
    val hasIpv4 = isLast && groups.last().isIpv4()
    val isValid = groups.dropLast(if (hasIpv4) 1 else 0).all { group ->
        group.length in 1..4 && group.all { it.isHexDigit() }
    }
    return if (isValid) groups.size + (if (hasIpv4) 1 else 0) else null
}

private fun Char.isHexDigit() = this in '0'..'9' || this in 'a'..'f' || this in 'A'..'F'
