package io.jeph.apollo.assistant.orb.pip.hat

import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.PIP_SIZE
import kotlin.math.hypot

/** How fast the head goes across the screen, in its own radii per second, with y pointing up. */
internal class HeadSpeed {
    var x = 0f
        private set
    var y = 0f
        private set
    private var last: OrbPlace? = null

    /** [spot] is where the bubble is on the screen, or null while something else moves it. */
    fun follow(spot: OrbPlace?, seconds: Float) {
        val from = last
        last = spot
        x = 0f
        y = 0f
        if (from == null || spot == null || seconds <= 0f) return
        val radius = PIP_SIZE * spot.diameter / 2
        x = (spot.centerX - from.centerX) / radius / seconds
        y = (from.centerY - spot.centerY) / radius / seconds
        val speed = hypot(x, y)
        if (speed < MAX_SPEED) return
        x *= MAX_SPEED / speed
        y *= MAX_SPEED / speed
    }

    /** What sits on the head moves on it as well. */
    fun add(x: Float, y: Float) {
        this.x += x
        this.y += y
    }
}

private const val MAX_SPEED = 14f
