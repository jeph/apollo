package io.jeph.apollo.assistant.orb

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.sin
import kotlin.random.Random

/** The livelier moves of a resting bubble, never the same one twice in a row. */
internal class OrbFidgets(private val random: Random) {
    private var fidget: Fidget? = null
    private var last: Fidget? = null
    private var side = 1f
    private var elapsed = 0f
    private var pause = nextPause()
    private val progress get() = fidget?.let { elapsed / it.seconds } ?: 0f

    val moving get() = fidget != null

    /** How much faster the colours flow. */
    val surge get() = fidget?.let { it.surge * swell(progress) } ?: 0f

    /** How far the inside is turned against the outline. */
    val sway get() = fidget?.let { side * it.sway(progress) } ?: 0f

    /** How far the body reaches up, or down to its sides when negative. */
    val tall get() = fidget?.tall(progress) ?: 0f

    fun advance(seconds: Float, stretches: Boolean) {
        elapsed += seconds
        val current = fidget
        when {
            current != null -> if (elapsed >= current.seconds) stop()
            elapsed >= pause -> start(stretches)
        }
    }

    fun stop() {
        fidget = null
        elapsed = 0f
    }

    private fun start(stretches: Boolean) {
        val choices = Fidget.entries.filter { it != last && (stretches || it != Fidget.STRETCH) }
        last = choices.random(random)
        fidget = last
        side = if (random.nextBoolean()) 1f else -1f
        elapsed = 0f
        pause = nextPause()
    }

    private fun nextPause() = MIN_PAUSE + (MAX_PAUSE - MIN_PAUSE) * random.nextFloat()
}

private enum class Fidget(val seconds: Float, val surge: Float) {
    SLOSH(seconds = 2.6f, surge = 1.8f) {
        override fun sway(progress: Float) =
            SLOSH_SWAY * swell(progress) * sin(SLOSHES * TURN * progress)
    },
    STRETCH(seconds = 2.4f, surge = 0.5f) {
        override fun tall(progress: Float): Float {
            if (progress < REACHED) return STRETCH_HEIGHT * smooth(progress / REACHED)
            val release = (progress - REACHED) / (1f - REACHED)
            return STRETCH_HEIGHT * exp(-WOBBLE_FADE * release) * cos(WOBBLES * TURN * release)
        }
    },
    SWIRL(seconds = 3f, surge = 3f) {
        override fun sway(progress: Float) = SWIRL_SWAY * swell(progress)
    };

    open fun sway(progress: Float) = 0f

    open fun tall(progress: Float) = 0f
}

private fun swell(progress: Float) =
    smooth(progress / SWELL) * smooth((1f - progress) / (1f - SWELL))

private fun smooth(x: Float) = (1f - cos(x.coerceIn(0f, 1f) * TURN / 2)) / 2

private const val MIN_PAUSE = 5f
private const val MAX_PAUSE = 12f
private const val SWELL = 0.3f
private const val SLOSH_SWAY = 0.85f
private const val SLOSHES = 1.5f
private const val SWIRL_SWAY = 1.6f
private const val STRETCH_HEIGHT = 0.14f
private const val REACHED = 0.4f
private const val WOBBLES = 2.5f
private const val WOBBLE_FADE = 5f
private const val TURN = 2 * PI.toFloat()
