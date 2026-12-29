package io.jeph.apollo.assistant.orb

internal enum class OrbMood(val isWorking: Boolean = false, val hasNews: Boolean = false) {
    RESTING,
    WORKING(isWorking = true),
    UNREAD(hasNews = true),

    /** Hermes still works, while something from elsewhere waits for the user. */
    WORKING_UNREAD(isWorking = true, hasNews = true)
}
