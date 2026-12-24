package io.jeph.apollo.control

private const val MAX_LENGTH = 200
private const val JOINERS = "\u200c\u200d"
private val INVISIBLE = Regex("(?![$JOINERS])\\p{Cf}")
private val BLANKS = Regex("[\\p{Cc}\\p{Z}\u115f\u1160\u2800\u3164\uffa0]+")

/** Text from another app on one line, without characters that reorder or hide text. */
internal fun plainLabel(text: String): String {
    val plain = text.take(MAX_LENGTH)
        .replace(INVISIBLE, "")
        .replace(BLANKS, " ")
        .trim { it == ' ' || it in JOINERS }
    return if (text.length > MAX_LENGTH && plain.isNotEmpty()) "$plain…" else plain
}
