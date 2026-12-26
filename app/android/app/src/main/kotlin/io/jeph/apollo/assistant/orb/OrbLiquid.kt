package io.jeph.apollo.assistant.orb

import kotlin.math.cosh
import kotlin.math.hypot
import kotlin.math.sinh

/** Moving or speaking pulls the bubble into a drop, which then wobbles. Its area never changes. */
internal class OrbLiquid {
    private val stretch = Wobble(STRETCH_STIFFNESS, STRETCH_FRICTION)
    private val lag = Wobble(LAG_STIFFNESS, LAG_FRICTION)
    private val speech = Wobble(SPEECH_STIFFNESS, SPEECH_FRICTION)
    private var last: OrbPlace? = null

    /** How far the body trails behind, with y pointing up. */
    val lagX get() = lag.x
    val lagY get() = lag.y

    /** Whether it has recovered from being moved, whatever its speech does. */
    val still get() = stretch.still && lag.still

    /** How much the inside is moving, about 1 in a fast drag. */
    val stir get() = hypot(lag.x, lag.y) / LAG

    /** Undoes the stretch, as the symmetric matrix xx, xy, yy. */
    val unstretch: FloatArray
        get() {
            val x = stretch.x - speech.x
            val amount = hypot(x, stretch.y)
            val scale = if (amount == 0f) 1f else sinh(amount) / amount
            return floatArrayOf(
                cosh(amount) - scale * x,
                -scale * stretch.y,
                cosh(amount) + scale * x
            )
        }

    /**
     * [spot] is where the bubble is on the screen, or null while something else moves it. Speaking
     * pulls it [taller], or flatter below 0. In silence, which is null, it bounces back into shape.
     */
    fun advance(spot: OrbPlace?, elapsedMs: Long, taller: Float? = null) {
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
        speech.friction = if (taller == null) SILENCE_FRICTION else SPEECH_FRICTION
        speech.advance(taller ?: 0f, 0f, seconds)
    }

    fun stop() {
        stretch.stop()
        lag.stop()
        speech.stop()
        last = null
    }

    private fun settle(x: Float, y: Float, pull: Float, seconds: Float) {
        stretch.advance(STRETCH * pull * (x * x - y * y), STRETCH * pull * 2 * x * y, seconds)
        lag.advance(-LAG * pull * x, -LAG * pull * y, seconds)
    }
}

private val ELSEWHERE = OrbPlace(0f, 0f, 1f)
private const val STRETCH_STIFFNESS = 330f
private const val STRETCH_FRICTION = 5f
private const val LAG_STIFFNESS = 190f
private const val LAG_FRICTION = 5f
private const val SPEECH_STIFFNESS = 380f
private const val SPEECH_FRICTION = 17f
private const val SILENCE_FRICTION = 7f

// In bubble diameters per second: the speed that pulls half as hard as a fling.
private const val HALF_PULL_SPEED = 9f
private const val STRETCH = 0.18f
private const val LAG = 0.15f
