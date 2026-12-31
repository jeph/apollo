package io.jeph.apollo.assistant.orb.pip

/** Starts with the first frame of a move, however long that took. */
internal class MoveClock {
    private var elapsed: Float? = null
    val seconds get() = elapsed ?: 0f

    fun advance(seconds: Float) {
        elapsed = elapsed?.plus(seconds.coerceAtMost(LONGEST_STEP)) ?: 0f
    }

    fun reset() {
        elapsed = null
    }
}

/** A device that is busy shows the whole move a little slower and not only its end. */
private const val LONGEST_STEP = 0.1f
