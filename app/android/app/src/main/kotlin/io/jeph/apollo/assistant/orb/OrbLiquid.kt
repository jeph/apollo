package io.jeph.apollo.assistant.orb

import kotlin.math.ceil
import kotlin.math.cosh
import kotlin.math.hypot
import kotlin.math.sinh

/** Moving the bubble pulls it into a drop, which wobbles when it stops. Its area never changes. */
internal class OrbLiquid {
    private val stretch = Wobble(STRETCH_STIFFNESS, STRETCH_FRICTION)
    private val lag = Wobble(LAG_STIFFNESS, LAG_FRICTION)
    private var last: OrbPlace? = null

    /** Stretches the body upwards without a pull, or to its sides when negative. */
    var tall = 0f

    /** How far the body trails behind, with y pointing up. */
    val lagX get() = lag.x
    val lagY get() = lag.y
    val still get() = stretch.still && lag.still

    /** How much the inside is moving, about 1 in a fast drag. */
    val stir get() = hypot(lag.x, lag.y) / LAG

    /** Undoes the stretch, as the symmetric matrix xx, xy, yy. */
    val unstretch: FloatArray
        get() {
            val wide = stretch.x - tall
            val amount = hypot(wide, stretch.y)
            val scale = if (amount == 0f) 1f else sinh(amount) / amount
            return floatArrayOf(
                cosh(amount) - scale * wide,
                -scale * stretch.y,
                cosh(amount) + scale * wide
            )
        }

    /** [spot] is where the bubble is on the screen, or null while something else moves it. */
    fun advance(spot: OrbPlace?, elapsedMs: Long) {
        if (elapsedMs <= 0) return
        val seconds = elapsedMs / MILLIS_PER_SECOND
        val to = spot ?: ELSEWHERE
        val from = last.takeIf { spot != null } ?: to
        last = spot
        val dx = (to.centerX - from.centerX) / to.diameter
        val dy = (from.centerY - to.centerY) / to.diameter
        val distance = hypot(dx, dy)
        val pull = distance / (distance + HALF_PULL_SPEED * seconds)
        val scale = if (distance == 0f) 0f else 1 / distance
        settle(dx * scale, dy * scale, pull, seconds)
    }

    fun stop() {
        stretch.stop()
        lag.stop()
        tall = 0f
        last = null
    }

    private fun settle(x: Float, y: Float, pull: Float, seconds: Float) {
        stretch.advance(STRETCH * pull * (x * x - y * y), STRETCH * pull * 2 * x * y, seconds)
        lag.advance(-LAG * pull * x, -LAG * pull * y, seconds)
    }
}

private class Wobble(private val stiffness: Float, private val friction: Float) {
    var x = 0f
        private set
    var y = 0f
        private set
    private var speedX = 0f
    private var speedY = 0f
    val still get() = x == 0f && y == 0f && speedX == 0f && speedY == 0f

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
        val idle = targetX == 0f && targetY == 0f
        if (idle && hypot(x, y) < STILL && hypot(speedX, speedY) < STILL_SPEED) stop()
    }

    fun stop() {
        x = 0f
        y = 0f
        speedX = 0f
        speedY = 0f
    }
}

private val ELSEWHERE = OrbPlace(0f, 0f, 1f)
private const val STEP_SECONDS = 0.004f
private const val MAX_STEP_SECONDS = 0.1f
private const val STRETCH_STIFFNESS = 330f
private const val STRETCH_FRICTION = 5f
private const val LAG_STIFFNESS = 190f
private const val LAG_FRICTION = 5f

// In bubble diameters per second: the speed that pulls half as hard as a fling.
private const val HALF_PULL_SPEED = 9f
private const val STRETCH = 0.18f
private const val LAG = 0.15f
private const val STILL = 0.002f
private const val STILL_SPEED = 0.04f
