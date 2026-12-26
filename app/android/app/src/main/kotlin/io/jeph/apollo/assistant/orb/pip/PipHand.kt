package io.jeph.apollo.assistant.orb.pip

/** In radii of the bubble from its centre, with y pointing up. */
internal data class Spot(val x: Float, val y: Float)

/** Where the hands go. The inner one is on the side of the middle of the screen. */
internal enum class PipPose(val inner: Spot, val outer: Spot) {
    REST(inner = Spot(x = -0.84f, y = -0.42f), outer = Spot(x = 0.62f, y = -0.6f)),
    THINK(inner = Spot(x = -0.5f, y = -0.76f), outer = Spot(x = -0.02f, y = -0.57f)),
    WAVE(inner = Spot(x = -0.86f, y = 0.56f), outer = REST.outer),
    LISTEN(inner = Spot(x = -0.9f, y = 0.12f), outer = REST.outer),
    TALK(inner = Spot(x = -0.92f, y = -0.25f), outer = Spot(x = 0.8f, y = -0.34f)),
    COVER_EARS(inner = Spot(x = -0.8f, y = 0.1f), outer = Spot(x = 0.66f, y = 0.08f))
}

internal class PipHand(private val rest: Spot) {
    var x = rest.x
        private set
    var y = rest.y
        private set

    fun rest() {
        x = rest.x
        y = rest.y
    }

    /** Goes this [share] of the way to a place beside the [spot]. */
    fun reach(spot: Spot, share: Float, besideX: Float = 0f, besideY: Float = 0f) {
        x += (spot.x + besideX - x) * share
        y += (spot.y + besideY - y) * share
    }

    fun shift(byX: Float, byY: Float) {
        x += byX
        y += byY
    }
}
