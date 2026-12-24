package io.jeph.apollo.control

import java.net.URI
import java.net.URISyntaxException

private val DIALABLE = Regex("[+0-9A-Za-z().,;= -]+")

internal enum class LinkScheme { HTTPS, HTTP, GEO, TEL, SMS, SMSTO, MAILTO }

internal data class SafeLink(val scheme: LinkScheme, val uri: String)

internal fun parseSafeLink(link: String): SafeLink? {
    val uri = parseUri(link)
    val scheme = LinkScheme.entries.find { it.name.equals(uri?.scheme, ignoreCase = true) }
    if (uri == null || scheme == null || !uri.isSafe(scheme)) return null
    return SafeLink(scheme, scheme.name.lowercase() + link.drop(scheme.name.length))
}

private fun URI.isSafe(scheme: LinkScheme): Boolean = when (scheme) {
    LinkScheme.HTTPS, LinkScheme.HTTP -> host != null && rawUserInfo == null
    LinkScheme.TEL -> rawFragment == null && DIALABLE.matches(schemeSpecificPart)
    LinkScheme.GEO, LinkScheme.SMS, LinkScheme.SMSTO, LinkScheme.MAILTO -> isOpaque
}

private fun parseUri(link: String): URI? = try {
    URI(link)
} catch (_: URISyntaxException) {
    null
}
