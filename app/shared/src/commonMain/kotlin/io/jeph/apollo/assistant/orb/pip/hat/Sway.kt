package io.jeph.apollo.assistant.orb.pip.hat

import kotlin.math.ceil
import kotlin.math.hypot

/** How far something soft trails behind a head that moves across the screen, with y pointing up. */
internal class Sway {
    var x = 0f
        private set
    var y = 0f
        private set
    private var speedX = 0f
    private var speedY = 0f
    val moving get() = x != 0f || y != 0f || speedX != 0f || speedY != 0f

    fun stop() {
        x = 0f
        y = 0f
        speedX = 0f
        speedY = 0f
    }

    fun advance(head: HeadSpeed, seconds: Float) {
        val pull = hypot(head.x, head.y) * DRAG
        val share = -DRAG * if (pull > MAX_SWAY) MAX_SWAY / pull else 1f
        val toX = head.x * share
        val toY = head.y * share
        val steps = ceil(seconds / STEP_SECONDS).toInt()
        val step = seconds / steps.coerceAtLeast(1)
        repeat(steps) {
            speedX += (SPRING * (toX - x) - FRICTION * speedX) * step
            speedY += (SPRING * (toY - y) - FRICTION * speedY) * step
            x += speedX * step
            y += speedY * step
        }
        val isOver = pull == 0f && hypot(x, y) < STILL && hypot(speedX, speedY) < SLOW
        if (isOver) stop()
    }
}

private const val STEP_SECONDS = 0.005f

/** Of the speed of the head. A quick drag gets close to [MAX_SWAY]. */
private const val DRAG = 0.07f
private const val MAX_SWAY = 0.45f

// Swings once past its rest and settles within about half a second.
private const val SPRING = 200f
private const val FRICTION = 16f
private const val STILL = 0.01f
private const val SLOW = 0.15f
