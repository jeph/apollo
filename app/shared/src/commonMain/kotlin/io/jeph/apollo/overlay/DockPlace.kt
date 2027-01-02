package io.jeph.apollo.overlay

/** Where a bubble rests. The [verticalPosition] goes from 0 at the top to 1 at the bottom. */
class DockPlace(rightEdge: Boolean, verticalPosition: Float) {
    var rightEdge = rightEdge
        private set
    var verticalPosition = verticalPosition
        private set

    /** The user dropped the bubble here. */
    fun moveTo(rightEdge: Boolean, verticalPosition: Float) {
        this.rightEdge = rightEdge
        this.verticalPosition = verticalPosition
    }
}
