package io.jeph.apollo.speech

import java.text.Normalizer
import java.util.Locale

private const val RECENT_WORDS = 12
private const val NEXT_WORDS = 4

private const val UNSPACED_SCRIPTS =
    """\p{sc=Han}\p{sc=Hiragana}\p{sc=Katakana}\p{sc=Thai}\p{sc=Lao}\p{sc=Khmer}\p{sc=Myanmar}"""
private val word =
    Regex("""[$UNSPACED_SCRIPTS]|[\p{L}\p{M}\p{N}'’&&[^$UNSPACED_SCRIPTS]]+""")
private val ignoredInWords = Regex("""[\p{M}'’]""")

internal class Word(val start: Int, val text: String)

internal fun words(text: String): List<Word> = word.findAll(text)
    .map { Word(it.range.first, normalized(it.value)) }
    .filter { it.text.isNotEmpty() }
    .toList()

private fun normalized(word: String) =
    Normalizer.normalize(word.lowercase(Locale.ROOT), Normalizer.Form.NFKD)
        .replace(ignoredInWords, "")

internal class SpokenReply(text: String) {
    private val words by lazy { words(text) }
    private var spokenTo: Int? = null

    // Some voices never report progress. Any word of the reply may then be the one being spoken.
    private val nextWord: Int?
        get() = spokenTo?.let { end -> words.binarySearchBy(end) { it.start } }
            ?.let { if (it < 0) -it - 1 else it }

    /** Where in the reply the first of [heardWords] just heard may have been spoken. */
    fun recentWord(heardWords: Int): Int =
        ((nextWord ?: 0) - RECENT_WORDS - heardWords).coerceAtLeast(0)

    fun progress(end: Int) {
        spokenTo = end
    }

    fun wordsAround(from: Int): List<String> {
        val end = nextWord?.let { minOf(it + NEXT_WORDS, words.size) } ?: words.size
        return words.subList(minOf(from, end), end).map { it.text }
    }
}
