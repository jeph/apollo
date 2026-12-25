package io.jeph.apollo.assistant.orb

import kotlin.math.ceil
import kotlin.math.hypot

/** Springs toward a target and overshoots it. */
internal class Wobble(private val stiffness: Float, private val friction: Float) {
    var x = 0f
        private set
    var y = 0f
        private set
    private var speedX = 0f
    private var speedY = 0f

    /** Whether it has come to rest at its target. */
    var settled = true
        private set
    val still get() = settled && x == 0f && y == 0f

    fun advance(targetX: Float, targetY: Float, seconds: Float) {
        val time = seconds.coerceAtMost(MAX_STEP_SECONDS)
        val steps = ceil(time / STEP_SECONDS).toInt()
        val step = time / steps
        repeat(steps) {
            speedX += (stiffness * (targetX - x) - friction * speedX) * step
            speedY += (stiffness * (targetY - y) - friction * speedY) * step
            x += speedX * step
            y += speedY * step
        }
        settled = hypot(x - targetX, y - targetY) < NEAR && hypot(speedX, speedY) < SLOW
        if (settled) rest(targetX, targetY)
    }

    fun stop() {
        rest(0f, 0f)
        settled = true
    }

    private fun rest(atX: Float, atY: Float) {
        x = atX
        y = atY
        speedX = 0f
        speedY = 0f
    }
}

private const val STEP_SECONDS = 0.004f
private const val MAX_STEP_SECONDS = 0.1f
private const val NEAR = 0.002f
private const val SLOW = 0.04f
