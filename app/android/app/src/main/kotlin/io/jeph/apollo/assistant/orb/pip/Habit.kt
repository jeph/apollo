package io.jeph.apollo.assistant.orb.pip

/** A short move that comes back after every [pause], in seconds. */
internal class Habit(private val length: () -> Float, private val pause: () -> Float) {
    private var left = pause()
    private var end = 0f

    /** Seconds since the move began, or null during the pause. */
    var elapsed: Float? = null
        private set

    fun advance(seconds: Float) {
        val moved = elapsed?.plus(seconds)
        when {
            moved == null -> {
                left -= seconds
                if (left <= 0f) start()
            }

            moved >= end -> stop()

            else -> elapsed = moved
        }
    }

    /** Ends a move that has begun, without another one. */
    fun finish(seconds: Float) {
        if (elapsed != null) advance(seconds)
    }

    fun start() {
        elapsed = 0f
        end = length()
    }

    fun stop() {
        elapsed = null
        left = pause()
    }
}
