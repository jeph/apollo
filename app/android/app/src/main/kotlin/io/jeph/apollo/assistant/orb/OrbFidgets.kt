package io.jeph.apollo.assistant.orb

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random

/** The livelier moves of a resting bubble. */
internal class OrbFidgets(private val random: Random) {
    private var fidget: Fidget? = null
    private var side = 1f
    private var elapsed = 0f
    private var pause = nextPause()
    private val progress get() = fidget?.let { elapsed / it.seconds } ?: 0f

    val moving get() = fidget != null

    /** How much faster the colours flow. */
    val surge get() = fidget?.let { it.surge * swell(progress) } ?: 0f

    /** How far the inside is turned against the outline. */
    val sway get() = fidget?.let { side * it.sway(progress) } ?: 0f

    fun advance(seconds: Float) {
        elapsed += seconds
        val current = fidget
        when {
            current != null -> if (elapsed >= current.seconds) stop()
            elapsed >= pause -> start()
        }
    }

    fun stop() {
        fidget = null
        elapsed = 0f
    }

    private fun start() {
        fidget = Fidget.entries.random(random)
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
    SWIRL(seconds = 3f, surge = 3f) {
        override fun sway(progress: Float) = SWIRL_SWAY * swell(progress)
    };

    abstract fun sway(progress: Float): Float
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
private const val TURN = 2 * PI.toFloat()
