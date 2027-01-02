package io.jeph.apollo.overlay

import kotlin.math.floor

const val FRAME_RATE = 30

/** A display that is said to refresh at 60 Hz can do so at 59.94 Hz. */
private const val REFRESH_TOLERANCE = 0.1f

/**
 * At least about [rate], but with the same number of refreshes of the display between any two
 * frames. Motion stutters if that number changes, as with 60 frames a second at 90 Hz.
 */
fun evenFrameRate(rate: Int, refreshRate: Float): Float {
    val refreshes = floor(refreshRate / rate + REFRESH_TOLERANCE)
    return if (refreshes < 1f) rate.toFloat() else refreshRate / refreshes
}
