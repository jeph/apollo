package io.jeph.apollo.control

internal object ControlTiming {
    /** For all waiting within one action, since Hermes gives up on it after 150 s. */
    const val WAITING_MS = 110_000L

    /** For one action including settling. */
    const val ACTING_MS = 10_000L

    /** Dart asks for a picture right after it asks for the list, if it wants one. */
    const val PICTURE_STARTS_MS = 500L

    /** Dart gives up after 5 s, and Android's own way of taking a picture may still follow. */
    const val PICTURE_TAKES_MS = 1_900L

    /** Hermes acts on what it saw within this time, or has to look again. */
    const val LOOK_LASTS_MS = 120_000L
    const val SHEET_CLOSES_MS = 3_000L
    const val OVERLAY_MOVES_MS = 1_000L
    const val TEXT_ARRIVES_MS = 1_000L
}

/** The screen has settled once it was quiet for [quietMs], or after [longestMs] at the latest. */
internal enum class Pace(val quietMs: Long, val longestMs: Long) {
    ACTION(quietMs = 400, longestMs = 3_000),
    APP_START(quietMs = 800, longestMs = 6_000)
}
