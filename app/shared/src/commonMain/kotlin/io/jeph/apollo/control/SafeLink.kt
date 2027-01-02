package io.jeph.apollo.control

private const val OPAQUE = "-_.!~*'();/?:@&=+$,[]"
private const val PATH = "-_.!~*'();/:@&=+$,"
private val ESCAPED = Regex("%([0-9A-Fa-f]{2})")
private val DIALABLE = Regex("[+0-9A-Za-z().,;= -]+")

const val UNSAFE_LINK =
    "Apollo only opens valid https, http, geo, tel, sms, smsto and mailto links, " +
        "without user info or dial codes."

const val NO_LINK_HANDLER = "No app on this device opens such links."

enum class LinkScheme { HTTPS, HTTP, GEO, TEL, SMS, SMSTO, MAILTO }

data class SafeLink(val scheme: LinkScheme, val uri: String) {
    /** The host of a web link. */
    val host: String?
        get() = when (scheme) {
            LinkScheme.HTTPS, LinkScheme.HTTP ->
                uri.drop(scheme.name.length + 1).substringBefore('#').webAddress()?.host

            else -> null
        }
}

/** Is as strict as `java.net.URI`. */
fun parseSafeLink(link: String): SafeLink? {
    val name = link.substringBefore(':').lowercase()
    val scheme = LinkScheme.entries.find { it.name.lowercase() == name } ?: return null
    val rest = link.drop(name.length + 1)
    return if (rest.isSafe(scheme)) SafeLink(scheme, "$name:$rest") else null
}

private fun String.isSafe(scheme: LinkScheme): Boolean {
    val address = substringBefore('#')
    return substringAfter('#', "").isMadeOf(OPAQUE) &&
        when (scheme) {
            LinkScheme.HTTPS, LinkScheme.HTTP -> address.isSafeOnTheWeb()

            LinkScheme.TEL -> '#' !in this && address.isDialable()

            LinkScheme.GEO, LinkScheme.SMS, LinkScheme.SMSTO, LinkScheme.MAILTO ->
                address.isNotEmpty() && address.first() != '/' && address.isMadeOf(OPAQUE)
        }
}

private fun String.isSafeOnTheWeb(): Boolean {
    val address = webAddress() ?: return false
    return address.isValid &&
        address.path.substringBefore('?').isMadeOf(PATH) &&
        address.path.substringAfter('?', "").isMadeOf(OPAQUE)
}

private fun String.isDialable() = isMadeOf(OPAQUE) &&
    DIALABLE.matches(
        ESCAPED.replace(this) { it.groupValues[1].toInt(radix = 16).toChar().toString() }
    )

private fun String.isMadeOf(symbols: String) = ESCAPED.replace(this, "").all {
    it.isAsciiLetterOrDigit() || it in symbols || it.isFromAnotherScript()
}

private fun Char.isFromAnotherScript() = this > '\u0080' && !isISOControl() && !isWhitespace()
