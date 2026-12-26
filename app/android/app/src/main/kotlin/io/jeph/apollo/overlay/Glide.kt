package io.jeph.apollo.overlay

import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.hypot

/** How a bubble gets faster, in dp per second², [distance] dp before its goal at this [speed]. */
internal fun interface Pull {
    fun at(distance: Float, speed: Float): Float
}

/** Slows down like a thrown balloon and drifts to the edge, where it arrives gently. */
private val DRIFT = Pull { distance, speed ->
    val closeness = 1f - (abs(distance) / EDGE_AIR).coerceAtMost(1f)
    val drag = DRAG + (EDGE_DRAG - DRAG) * closeness
    (EDGE_PULL * distance).coerceIn(-MAX_EDGE_PULL, MAX_EDGE_PULL) - drag * speed
}

/** Only slows down when the goal is where the [DRAG] would stop it anyway. */
private val COAST = spring(DRAG)
private val RETURN = spring(16f)
private val CUSHION = spring(frequency = 40f, damping = 0.6f)

private fun spring(frequency: Float, damping: Float = 1f) = Pull { distance, speed ->
    frequency * (frequency * distance - 2 * damping * speed)
}

/**
 * The way of a released bubble along one axis, in dp and seconds. Beyond the [goal] in the direction
 * [outward], a cushion sends it back.
 */
internal class Glide(
    position: Float,
    speed: Float,
    private val goal: Float,
    private val pull: Pull,
    private val outward: Float = 0f
) {
    var position = position
        private set
    var speed = speed
        private set
    val distance get() = goal - position

    fun advance(seconds: Float) {
        val pull = if (distance * outward < 0f) CUSHION else pull
        speed += pull.at(distance, speed) * seconds
        position += speed * seconds
    }
}

internal class Flight(val x: Glide, val y: Glide) {
    val speed get() = hypot(x.speed, y.speed)
    val distance get() = hypot(x.distance, y.distance)
    val hasLanded get() = distance < LANDED_DISTANCE && speed < LANDED_SPEED

    fun advance(seconds: Float) {
        val steps = ceil(seconds / MAX_STEP).toInt()
        repeat(steps) {
            x.advance(seconds / steps)
            y.advance(seconds / steps)
        }
    }
}

/** In dp from the top left corner, and in dp per second. */
internal class Release(val x: Float, val y: Float, speedX: Float, speedY: Float) {
    val speedX = speedX.coerceIn(-MAX_SPEED, MAX_SPEED)
    val speedY = speedY.coerceIn(-MAX_SPEED, MAX_SPEED)

    /** Where it would stop if nothing pulled it. */
    val stopY get() = y + speedY / DRAG

    /** Whether it goes to the right edge after a drag that went [draggedX] to the right. */
    fun goesRight(width: Float, draggedX: Float): Boolean {
        val isUpOrDown = abs(speedX) < abs(speedY) * MIN_SIDEWAYS_RATIO
        val isTwitch = abs(draggedX) < MIN_FLICK_TRAVEL
        val carry = if (isUpOrDown || isTwitch) 0f else speedX / DRAG
        return if (abs(carry) >= CROSSING_CARRY) carry > 0f else x + carry >= width / 2
    }

    /** [heights] are the ones it can rest at. */
    fun toEdge(goalX: Float, goalY: Float, right: Boolean, heights: ClosedRange<Float>): Flight {
        val outwardY = when {
            goalY <= heights.start -> -1f
            goalY >= heights.endInclusive -> 1f
            else -> 0f
        }
        return Flight(
            Glide(x, speedX, goalX, DRIFT, outward = if (right) 1f else -1f),
            Glide(y, speedY, goalY, COAST, outwardY)
        )
    }

    fun backTo(goalX: Float, goalY: Float) =
        Flight(Glide(x, speedX, goalX, RETURN), Glide(y, speedY, goalY, RETURN))
}

private const val DRAG = 4.5f
private const val EDGE_DRAG = 10f
private const val EDGE_AIR = 80f
private const val EDGE_PULL = 49f
private const val MAX_EDGE_PULL = 1_800f
private const val MAX_SPEED = 3_500f
private const val MAX_STEP = 1 / 240f
private const val LANDED_DISTANCE = 0.5f
private const val LANDED_SPEED = 10f
private const val MIN_SIDEWAYS_RATIO = 0.6f
private const val MIN_FLICK_TRAVEL = 12f

/** A flick this strong also crosses a tablet. */
private const val CROSSING_CARRY = 160f
