package io.jeph.apollo.assistant

import android.graphics.Rect
import io.jeph.apollo.assistant.orb.OrbPlace

// The seat in Dart's AssistantSheetControls once its card has stopped moving.
private const val SEAT_ABOVE_BOTTOM = 98f
private const val SEAT_DIAMETER = 84f
private const val ROUNDING = 2f

internal fun restingSeat(screen: Rect, density: Float) = OrbPlace(
    screen.exactCenterX(),
    screen.bottom - SEAT_ABOVE_BOTTOM * density,
    SEAT_DIAMETER * density
)

internal class OrbSeat(private val rest: OrbPlace, private var stale: OrbPlace?) {
    var settled = false
        private set
    private var reported = rest
    var hidden = false
        private set
    val place get() = if (settled) {
        reported
    } else {
        reported.copy(centerY = minOf(reported.centerY, rest.centerY))
    }

    // The card slides in from below, and until then Dart may repeat the seat of the last opening.
    fun report(seat: OrbPlace?) {
        if (seat != null && seat == stale) return
        stale = null
        hidden = seat == null
        reported = seat ?: return
        if (seat.centerY <= rest.centerY + ROUNDING) settled = true
    }
}
