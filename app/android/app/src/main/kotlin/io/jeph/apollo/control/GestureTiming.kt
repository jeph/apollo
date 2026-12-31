package io.jeph.apollo.control

/** How long the fingers of Apollo take. */
internal object GestureTiming {
    const val TAP_MS = 60L
    const val BETWEEN_TAPS_MS = 100L
    const val SWIPE_MS = 400L
    const val GLIDE_MS = 250L
    const val DRAG_MS = 900L
    const val PINCH_MS = 700L

    /** Fingers that rest before they let go don't fling what they moved. */
    const val DROP_MS = 200L

    /** On top of what Android takes for a long press. */
    const val HOLD_MARGIN_MS = 300L
}
