package io.jeph.apollo.assistant.orb

/**
 * What decides how much Pip may move. Whoever draws him has to draw him again when any of it
 * changes, because he may be resting.
 */
interface Device {
    /** False while the screen is off, and for users who don't want animations. */
    val isAnimated: Boolean

    /** It saves power. */
    val isSaving: Boolean
}
