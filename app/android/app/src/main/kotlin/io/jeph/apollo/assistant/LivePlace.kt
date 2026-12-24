package io.jeph.apollo.assistant

import io.jeph.apollo.overlay.DockPlace

private const val BOTTOM = 1f

internal interface LivePlaceStore {
    val last: DockPlace?

    fun save(place: DockPlace)
}

/** Where the bubble is during a Live call, which is where the user last dropped it in one. */
internal class LivePlace private constructor(
    private val store: LivePlaceStore,
    rightEdge: Boolean,
    verticalPosition: Float
) : DockPlace(rightEdge, verticalPosition) {
    override fun moveTo(rightEdge: Boolean, verticalPosition: Float) {
        if (rightEdge == this.rightEdge && verticalPosition == this.verticalPosition) return
        super.moveTo(rightEdge, verticalPosition)
        store.save(this)
    }

    companion object {
        /** The first call starts in the bottom corner away from the [chats]. */
        fun next(store: LivePlaceStore, chats: DockPlace?): LivePlace {
            val last = store.last ?: DockPlace(rightEdge = chats?.rightEdge != true, BOTTOM)
            return LivePlace(store, last.rightEdge, last.verticalPosition)
        }
    }
}
