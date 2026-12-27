package io.jeph.apollo.assistant

import io.jeph.apollo.overlay.BUBBLE_RADIUS
import io.jeph.apollo.overlay.DOCK_INSET
import io.jeph.apollo.overlay.DockPlace

private const val BOTTOM = 1f

/** What Apollo's own text field takes at the bottom, and a gap above it. */
private const val TEXT_FIELD = 84

/** The lowest place in Apollo that leaves its text field free. Screen height in dp. */
internal fun aboveTextField(screenHeight: Float): Float {
    val travel = (screenHeight - 2 * DOCK_INSET).coerceAtLeast(1f)
    return (BOTTOM - (TEXT_FIELD + BUBBLE_RADIUS - DOCK_INSET) / travel).coerceAtLeast(0f)
}

internal interface LivePlaceStore {
    val last: DockPlace?

    fun save(place: DockPlace)
}

/** Where the bubble is during a Live call, which is where the user last dropped it in one. */
internal class LivePlace private constructor(
    private val store: LivePlaceStore,
    rightEdge: Boolean,
    verticalPosition: Float,
    private var dropped: Boolean
) : DockPlace(rightEdge, verticalPosition) {
    private var shown = false

    /**
     * Shows the bubble here. That leaves the text field free while Apollo [isInFront], unless the
     * user dropped the bubble before.
     */
    fun rest(isInFront: Boolean, screenHeight: Float) {
        shown = true
        if (dropped) return
        super.moveTo(rightEdge, if (isInFront) aboveTextField(screenHeight) else BOTTOM)
    }

    override fun moveTo(rightEdge: Boolean, verticalPosition: Float) {
        if (rightEdge == this.rightEdge && verticalPosition == this.verticalPosition) return
        dropped = true
        super.moveTo(rightEdge, verticalPosition)
        store.save(this)
    }

    /** Keeps the bubble where it is when the call ends, unless a sheet hid it all along. */
    fun leaveTo(ownPlace: () -> DockPlace) {
        if (shown) ownPlace().moveTo(rightEdge, verticalPosition)
    }

    companion object {
        /** The first call starts in the bottom corner away from the [chats]. */
        fun next(store: LivePlaceStore, chats: DockPlace?): LivePlace {
            val last = store.last
            val place = last ?: DockPlace(rightEdge = chats?.rightEdge != true, BOTTOM)
            return LivePlace(store, place.rightEdge, place.verticalPosition, last != null)
        }
    }
}
