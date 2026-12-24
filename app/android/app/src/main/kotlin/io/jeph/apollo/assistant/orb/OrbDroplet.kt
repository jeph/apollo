package io.jeph.apollo.assistant.orb

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * Circles the bubble while Hermes works and falls into it when he finishes. Distances are shares of
 * the bubble's diameter, seen from its centre, with y pointing up.
 */
internal class OrbDroplet {
    var working = false

    /** How much of the droplet has formed. */
    var presence = 0f
        private set

    /** How far it has fallen into the bubble. */
    var fall = 0f
        private set
    private var angle = 0f
    private var landing = false

    val moving get() = presence > 0f || working
    val falling get() = fall > 0f

    /** The screen's edge cuts off one side of a docked bubble, so the orbit is steep and narrow. */
    val x get() = reach * (END_X * cos(angle) + SIDE_X * sin(angle))
    val y get() = reach * (END_Y * cos(angle) + SIDE_Y * sin(angle))

    /** From -1 behind the bubble to 1 in front of it. */
    val depth get() = sin(angle)
    val radius get() = RADIUS * presence * (1f + DEPTH_GROWTH * depth)
    private val reach get() = 1f - FALL_REACH * fall * fall

    /** Lets the droplet fall in, also when it has to come out from behind the bubble first. */
    fun land() {
        landing = presence > 0f
    }

    fun advance(seconds: Float, ease: Float) {
        if (falling) {
            fall += seconds / FALL_SECONDS
            if (fall >= 1f) vanish()
            return
        }
        val before = angle
        angle += SPEED * seconds
        val passedEnd = (before / HALF_TURN).toInt() != (angle / HALF_TURN).toInt()
        if (angle >= 2 * HALF_TURN) angle -= 2 * HALF_TURN
        if (landing && passedEnd) {
            // Both ends of the orbit lie outside the bubble, so the fall is always seen.
            angle = if (angle < HALF_TURN) 0f else HALF_TURN
            fall = seconds / FALL_SECONDS
            return
        }
        form(ease)
    }

    fun jumpToEnd() {
        vanish()
        if (working) presence = 1f
    }

    private fun form(ease: Float) {
        val stays = working || landing
        presence += ((if (stays) 1f else 0f) - presence) * ease
        if (!stays && presence < GONE) vanish()
    }

    private fun vanish() {
        presence = 0f
        fall = 0f
        angle = 0f
        landing = false
    }
}

private const val HALF_TURN = PI.toFloat()
private const val SPEED = 2.6f
private const val FALL_SECONDS = 0.7f
private const val FALL_REACH = 0.6f
private const val RADIUS = 0.1f
private const val DEPTH_GROWTH = 0.25f
private const val GONE = 0.01f
private const val END_X = 0.26f
private const val END_Y = 0.54f
private const val SIDE_X = 0.14f
private const val SIDE_Y = -0.08f
