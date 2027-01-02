package io.jeph.apollo.drawing

/** Lays out text in the app's own font, for a [Pen] to draw. */
interface Writer {
    /** Starts a new line wherever one would get wider than [room]. Lines are never cut off. */
    fun write(text: String, size: Float, color: Int, room: Float): Words

    /** These [words] aren't drawn any more. */
    fun forget(words: Words)
}

interface Words {
    /** As wide as the longest line. */
    val width: Float
    val height: Float
}
