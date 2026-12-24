package io.jeph.apollo.control

private const val MAX_LENGTH = 200
private const val EXCERPT_HEAD = 140
private const val EXCERPT_TAIL = 60
private const val JOINERS = "\u200c\u200d"
private val INVISIBLE = Regex("(?![$JOINERS])\\p{Cf}")
private val BLANKS = Regex("[\\p{Cc}\\p{Z}\u115f\u1160\u2800\u3164\uffa0]+")

/** Text from another app on one line, without characters that reorder or hide text. */
internal fun plainLabel(text: String) = plain(text.take(MAX_LENGTH))
    .let { if (text.length > MAX_LENGTH && it.isNotEmpty()) "$it…" else it }

/** Like [plainLabel], but a long text is cut in the middle, so that its end stays visible. */
internal fun plainExcerpt(text: String): String {
    val plain = plain(text)
    if (plain.length <= EXCERPT_HEAD + EXCERPT_TAIL) return plain
    val head = plain.take(EXCERPT_HEAD).dropLastWhile(Char::isHighSurrogate)
    val tail = plain.takeLast(EXCERPT_TAIL).dropWhile(Char::isLowSurrogate)
    return "$head … $tail"
}

private fun plain(text: String) = text
    .replace(INVISIBLE, "")
    .replace(BLANKS, " ")
    .trim { it == ' ' || it in JOINERS }
