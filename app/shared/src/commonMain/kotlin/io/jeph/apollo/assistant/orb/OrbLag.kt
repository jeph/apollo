package io.jeph.apollo.assistant.orb

import kotlin.math.hypot

/** How far the bubble trails behind while it is moved across the screen, and then wobbles. */
internal class OrbLag {
    private val wobble = Wobble(STIFFNESS, FRICTION)
    private var last: OrbPlace? = null
    val x get() = wobble.x

    /** Points up. */
    val y get() = wobble.y

    /** Whether it has recovered from being moved. */
    val still get() = wobble.still

    /** [spot] is where the bubble is on the screen, or null while something else moves it. */
    fun advance(spot: OrbPlace?, elapsedMs: Long) {
        if (elapsedMs <= 0) return
        val seconds = elapsedMs / MILLIS_PER_SECOND
        val to = spot ?: ELSEWHERE
        val from = last.takeIf { spot != null } ?: to
        last = spot
        val dx = (to.centerX - from.centerX) / to.diameter
        val dy = (from.centerY - to.centerY) / to.diameter
        val pull = -LAG / (hypot(dx, dy) + HALF_PULL_SPEED * seconds)
        wobble.advance(pull * dx, pull * dy, seconds)
    }

    fun stop() {
        wobble.stop()
        last = null
    }
}

private val ELSEWHERE = OrbPlace(0f, 0f, 1f)
private const val STIFFNESS = 190f
private const val FRICTION = 5f

// In bubble diameters per second: the speed that pulls half as hard as a fling.
private const val HALF_PULL_SPEED = 9f
private const val LAG = 0.15f
