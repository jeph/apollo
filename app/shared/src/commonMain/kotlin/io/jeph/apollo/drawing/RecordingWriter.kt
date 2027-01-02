package io.jeph.apollo.drawing

/** Only Flutter can measure its text, so it has to do that before the words can be drawn. */
internal class RecordingWriter(private val to: Recording) : Writer {
    private val unmeasured = ArrayDeque<RecordedWords>()

    /** What Flutter has to measure next. */
    val next get() = unmeasured.firstOrNull()

    override fun write(text: String, size: Float, color: Int, room: Float): Words =
        RecordedWords(to.nextNumber(), text, size, color, room).also { unmeasured += it }

    /** Takes the size of the [next] words. */
    fun measured(width: Float, height: Float) {
        unmeasured.removeFirst().size = width to height
    }

    override fun forget(words: Words) {
        words as RecordedWords
        if (!unmeasured.remove(words)) to.forget(words.number)
    }
}

internal class RecordedWords(
    val number: Float,
    val text: String,
    val fontSize: Float,
    val color: Int,
    val room: Float
) : Words {
    var size: Pair<Float, Float>? = null
    override val width get() = measured.first
    override val height get() = measured.second
    private val measured get() = checkNotNull(size) { "Measure “$text” first" }
}
