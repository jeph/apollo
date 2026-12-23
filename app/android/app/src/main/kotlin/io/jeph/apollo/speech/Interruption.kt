package io.jeph.apollo.speech

private const val NEW_WORDS = 3
private const val NEW_WORDS_BESIDE_ECHO = 5
private const val STOP = "stop"
private val COMMANDS = listOf(STOP, "wait", "pause", "cancel", "hold on", "never mind")

private const val ECHO_WORDS = 2
private const val ECHO_MISTAKES = 2

// One matching word is an echo only if it is long enough not to be "the" or "is".
private const val LONG_WORD_LETTERS = 4

// The user may well repeat a name from the reply, but hardly this many words in a row.
private const val UNMISTAKABLE_ECHO_WORDS = 6

private const val LETTERS_PER_MISTAKE = 3

private class Echo(val start: Int, val words: Int)

private class Heard(val userStart: Int, val userWords: List<String>, val newWords: Int)

internal class Interruption(private val reply: SpokenReply) {
    private var replyStart: Int? = null
    private var userStart: Int? = null
    private var newWordsNeeded = NEW_WORDS

    val started get() = userStart != null

    fun hear(text: String): Boolean {
        val words = words(text)
        val spoken = spokenMeanwhile(words.size)
        val heard = split(words, spoken)
        if (heard.userStart > 0) newWordsNeeded = NEW_WORDS_BESIDE_ECHO
        if (heard.newWords >= newWordsNeeded || heard.userWords.haveCommand(spoken)) {
            userStart = heard.userStart
        }
        return started
    }

    fun userWords(text: String): String = userStart?.let { text.fromWord(it) }.orEmpty()

    fun onlyStops(text: String): Boolean {
        val words = words(text)
        val heard = split(words, spokenMeanwhile(words.size))
        return heard.newWords == 1 && heard.userWords.last() == STOP
    }

    fun withoutEcho(text: String): String {
        val words = words(text)
        val rest = text.fromWord(split(words, spokenMeanwhile(words.size)).userStart)
        if (rest.isEmpty()) forget()
        return rest
    }

    fun forget() {
        replyStart = null
    }

    private fun spokenMeanwhile(heardWords: Int): List<String> {
        val start = replyStart ?: reply.recentWord(heardWords).also { replyStart = it }
        return reply.wordsAround(start)
    }
}

private fun String.fromWord(index: Int): String =
    if (index == 0) this else words(this).getOrNull(index)?.let { substring(it.start) }.orEmpty()

private fun List<String>.haveCommand(spoken: List<String>): Boolean {
    val said = joinToString(" ", " ", " ")
    return COMMANDS.any { command ->
        val isEcho = command.split(' ').all { word ->
            spoken.any { it.startsWith(word) || soundsLike(it, word) }
        }
        " $command " in said && !isEcho
    }
}

private fun split(words: List<Word>, spoken: List<String>): Heard {
    val heard = words.map { it.text }
    val isEcho = BooleanArray(heard.size)
    var userStart = 0
    echoes(heard, spoken).forEachIndexed { end, echo ->
        if (echo == null) return@forEachIndexed
        val newWords = (userStart until echo.start).count { !isEcho[it] }
        if (echo.words >= ECHO_WORDS || heard[end].length >= LONG_WORD_LETTERS) {
            isEcho.fill(true, echo.start, end + 1)
        }
        if (echo.words >= UNMISTAKABLE_ECHO_WORDS && newWords < NEW_WORDS) userStart = end + 1
    }
    val newWords = (userStart until heard.size).count { !isEcho[it] }
    return Heard(userStart, heard.drop(userStart), newWords)
}

/** The longest echo that ends at each heard word. It may contain a few misheard words. */
private fun echoes(heard: List<String>, spoken: List<String>): List<Echo?> {
    val endings = List(heard.size) { arrayOfNulls<Echo>(spoken.size) }

    fun before(heardIndex: Int, spokenIndex: Int): Echo? {
        val steps = 1..ECHO_MISTAKES + 1
        return steps.flatMap { back ->
            val row = endings.getOrNull(heardIndex - back)
            steps.mapNotNull { row?.getOrNull(spokenIndex - it) }
        }.maxByOrNull { it.words }
    }
    return heard.mapIndexed { heardIndex, word ->
        spoken.forEachIndexed { spokenIndex, candidate ->
            if (soundsLike(word, candidate)) {
                val earlier = before(heardIndex, spokenIndex)
                endings[heardIndex][spokenIndex] =
                    Echo(earlier?.start ?: heardIndex, (earlier?.words ?: 0) + 1)
            }
        }
        endings[heardIndex].filterNotNull().maxByOrNull { it.words }
    }
}

private fun soundsLike(first: String, second: String): Boolean {
    val allowed = maxOf(first.length, second.length) / LETTERS_PER_MISTAKE
    return first == second ||
        (
            minOf(first.length, second.length) + allowed >= maxOf(first.length, second.length) &&
                mistakes(first, second) <= allowed
            )
}

private fun mistakes(first: String, second: String): Int {
    var previous = IntArray(second.length + 1) { it }
    first.forEachIndexed { row, letter ->
        val current = IntArray(second.length + 1)
        current[0] = row + 1
        second.forEachIndexed { column, other ->
            current[column + 1] = minOf(
                previous[column] + if (letter == other) 0 else 1,
                previous[column + 1] + 1,
                current[column] + 1
            )
        }
        previous = current
    }
    return previous.last()
}
