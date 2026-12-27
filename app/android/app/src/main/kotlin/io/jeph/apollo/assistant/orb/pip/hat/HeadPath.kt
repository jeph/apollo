package io.jeph.apollo.assistant.orb.pip.hat

import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.PIP_SIZE
import kotlin.math.hypot

/** How far the head went across the screen, in its own radii and with y pointing up. */
internal class HeadPath {
    var x = 0f
        private set
    var y = 0f
        private set
    private var last: OrbPlace? = null

    /** [spot] is where the bubble is on the screen, or null while something else moves it. */
    fun follow(spot: OrbPlace?, seconds: Float) {
        val from = last
        last = spot
        if (from == null || spot == null) return
        val radius = PIP_SIZE * spot.diameter / 2
        val dx = (spot.centerX - from.centerX) / radius
        val dy = (from.centerY - spot.centerY) / radius
        val distance = hypot(dx, dy)
        if (distance == 0f) return
        // A hard throw would otherwise tear on what is soft.
        val share = (MAX_SPEED * seconds / distance).coerceAtMost(1f)
        x += dx * share
        y += dy * share
    }
}

/** In radii of the head per second. */
private const val MAX_SPEED = 14f
