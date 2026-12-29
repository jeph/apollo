package io.jeph.apollo.assistant.orb.pip.hat

/** A part of the screen around the middle of the head, in its radii and with y pointing up. */
internal class HatFrame(left: Float = 0f, right: Float = 0f, low: Float = 0f, high: Float = 0f) {
    var left = left
        private set
    var right = right
        private set
    var low = low
        private set
    var high = high
        private set
    private val corner = Point()

    /** Takes in all that a [hat] with a [glass] ball of that radius covers. */
    fun surround(hat: HatMotion, glass: Float) {
        left = 0f
        right = 0f
        low = 0f
        high = 0f
        corner.set(-glass, -glass, 0f)
        widen(hat.pose)
        corner.set(glass, glass, 0f)
        widen(hat.pose)
        for (index in 0 until CORNERS) {
            corner.set(
                hat.shape.side(index, axis = 0),
                hat.shape.side(index, axis = 1),
                hat.shape.side(index, axis = 2)
            )
            hat.turn.apply(corner)
            widen(hat.pose)
        }
    }

    private fun widen(pose: HatPose) {
        pose.apply(corner)
        left = minOf(left, corner.x)
        right = maxOf(right, corner.x)
        low = minOf(low, corner.y)
        high = maxOf(high, corner.y)
    }

    /** Every corner of the box has another combination of its sides. */
    private fun HatShape.side(corner: Int, axis: Int) =
        if (corner shr axis and 1 == 0) low[axis] else high[axis]
}

private const val CORNERS = 8
