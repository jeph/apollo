package io.jeph.apollo.control

import java.lang.Character.UnicodeScript
import java.text.Normalizer

private val ACCENTS_AND_INVISIBLES = Regex("""[\u0300-\u036F\uFE00-\uFE0F\p{Cf}]""")
private val NON_LETTERS = Regex("""[^\p{L}]+""")
private val UNSPACED_SCRIPTS = setOf(
    UnicodeScript.HAN,
    UnicodeScript.HIRAGANA,
    UnicodeScript.KATAKANA,
    UnicodeScript.HANGUL
)

internal fun normalised(text: String): String {
    val decomposed = Normalizer.normalize(text, Normalizer.Form.NFKD)
    val plain = ACCENTS_AND_INVISIBLES.replace(decomposed, "")
    val folded = Normalizer.normalize(plain, Normalizer.Form.NFKC)
        .lowercase()
        .replace("ß", "ss")
        .replace('ı', 'i')
        .replace('ł', 'l')
    return NON_LETTERS.replace(folded, " ").trim()
}

private fun Char.isUnspaced() = UnicodeScript.of(code) in UNSPACED_SCRIPTS

internal class Vocabulary(terms: String) {
    private val anyTerm = terms.split(',', '\n')
        .map(::normalised)
        .filter { it.isNotEmpty() }
        .joinToString("|") {
            val isUnspaced = it.any { letter -> letter.isUnspaced() }
            if (isUnspaced) it.replace(" ", " ?") else """(?<!\S)$it(?!\S)"""
        }
        .toRegex()

    fun matches(text: String): Boolean = anyTerm.containsMatchIn(normalised(text))
}
