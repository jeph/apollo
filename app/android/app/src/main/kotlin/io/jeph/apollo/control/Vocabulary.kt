package io.jeph.apollo.control

import java.lang.Character.UnicodeScript
import java.text.Normalizer

private val ACCENTS_AND_INVISIBLES = Regex("""[\u0300-\u036F\uFE00-\uFE0F\p{Cf}]""")
private val NON_LETTERS = Regex("""[^\p{L}]+""")
private val WHITESPACE = Regex("""\s+""")
private const val UNSPACED_LETTERS_PER_WORD = 2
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

internal fun wordCount(text: String): Int {
    val composed = Normalizer.normalize(text, Normalizer.Form.NFKC)
    val spacedWords = composed.split(WHITESPACE).count { word -> word.any { it.isSpacedLetter() } }
    val unspacedLetters = composed.count { it.isUnspaced() }
    return spacedWords + unspacedLetters.ceilDiv(UNSPACED_LETTERS_PER_WORD)
}

private fun Int.ceilDiv(divisor: Int) = (this + divisor - 1) / divisor

private fun Char.isUnspaced() = UnicodeScript.of(code) in UNSPACED_SCRIPTS

private fun Char.isSpacedLetter() =
    isLetter() && !isUnspaced() && UnicodeScript.of(code) != UnicodeScript.COMMON

internal class Vocabulary(terms: String, harmless: String = "") {
    private val harmlessPhrase = pattern(harmless)
    private val anyPhrase = pattern("$harmless,$terms")

    fun matches(text: String): Boolean =
        anyPhrase.findAll(normalised(text)).any { !harmlessPhrase.matches(it.value) }

    private fun pattern(terms: String): Regex = terms.split(',', '\n')
        .map(::normalised)
        .filter { it.isNotEmpty() }
        .joinToString("|") {
            val isUnspaced = it.any { letter -> letter.isUnspaced() }
            if (isUnspaced) it.replace(" ", " ?") else """(?<!\S)$it(?!\S)"""
        }
        .toRegex()
}
