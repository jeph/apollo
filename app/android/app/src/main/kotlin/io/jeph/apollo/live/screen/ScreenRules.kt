package io.jeph.apollo.live.screen

/** What counts as a change, and what a picture looks like. */
internal object ScreenRules {
    const val PICTURE_SHORT_SIDE = 720
    const val PICTURE_LONG_SIDE = 1_600
    const val JPEG_QUALITY = 80

    /** Lies over Apollo's own windows. The request to the fast model names it. */
    const val COVER_COLOR = 0xff808080.toInt()

    /** The screen is compared in square cells with two by two points each, in picture pixels. */
    const val CELL_SIZE = 16
    const val POINTS_PER_SIDE = 2

    /** How much brighter or darker a point must be, out of 255. */
    const val BRIGHTNESS_STEP = 12

    const val LOOK_EVERY_MS = 100L
    const val STILL_AFTER_MS = 400L

    /** The longest wait for a screen that never is still. */
    const val PICTURE_AFTER_MS = 5_000L

    /** Cells that keep moving for this long play something. Shorter pauses don't matter. */
    const val PLAYING_AFTER_MS = 3_000L
    const val PAUSED_AFTER_MS = 1_500L

    /**
     * The longest wait for what came back before. The dock of a new phone needs 700 ms, and
     * [STILL_AFTER_MS] more until it counts as still.
     */
    const val BACK_AFTER_MS = 1_200L

    /** Shares of the screen: a line of text is a change, a blinking cursor doesn't even move it. */
    const val CHANGED_SHARE = 0.006f
    const val MOVING_SHARE = 0.002f

    /** Room that something of Apollo leaves counts too, but only more than the bubble covers. */
    const val UNCOVERED_SHARE = 0.04f

    /** What moves this many cells beside something that plays belongs to it. */
    const val PLAYING_REACH = 2
}
