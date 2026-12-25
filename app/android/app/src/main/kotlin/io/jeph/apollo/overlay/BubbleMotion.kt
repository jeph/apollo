package io.jeph.apollo.overlay

import kotlin.math.abs
import kotlin.math.round

internal const val BUBBLE_DIAMETER = 64
internal const val BUBBLE_RADIUS = BUBBLE_DIAMETER / 2
internal const val DOCK_INSET = BUBBLE_RADIUS + 10
private const val EDGE_OVERHANG = 5

/** From the centre of a docked bubble to the side of its window that faces the screen. */
internal const val DOCK_REACH = BUBBLE_RADIUS + EDGE_OVERHANG
private const val STACK_STEP = 5f
private const val MAX_STACK_STEPS = 2
private const val FLICK_HORIZONTAL_RATIO = 0.8f
private const val MIN_FLICK_SPEED = 320f
private const val MIN_FLICK_TRAVEL = 12f
private const val VERTICAL_DEAD_ZONE = 220f
private const val CARRY_SECONDS = 0.22f

internal fun dockX(width: Int, density: Float, rightEdge: Boolean): Float {
    val center = (BUBBLE_RADIUS - EDGE_OVERHANG) * density
    return if (rightEdge) width - center else center
}

internal fun trailFollowers(front: BubbleFace, threads: List<BubbleFace>): Sequence<BubbleFace> =
    (sequenceOf(BubbleFace.LAUNCHER) + threads).filter { it.id != front.id }

internal fun collapsesPanel(tapped: String?, target: String?) = tapped != null && tapped == target

internal fun exceedsSlop(dx: Float, dy: Float, slop: Int) = dx * dx + dy * dy > slop * slop

internal fun stackOffset(index: Int, rightEdge: Boolean) =
    (index + 1).coerceAtMost(MAX_STACK_STEPS) * if (rightEdge) STACK_STEP else -STACK_STEP

// A window can only start on a whole pixel, and a bubble flying to it has to end up right there.
internal fun dockY(height: Int, inset: Float, position: Float) =
    inset + round((height - inset * 2) * position)

internal fun clearPosition(position: Float, other: Float, spacing: Float): Float {
    if (abs(position - other) >= spacing) return position
    val above = other - spacing
    val below = other + spacing
    val upward = (position < other && above >= 0f) || below > 1f
    return if (upward) above.coerceAtLeast(0f) else below
}

internal fun dockOnRight(
    x: Float,
    width: Float,
    travelX: Float,
    velocityX: Float,
    velocityY: Float
): Boolean {
    val horizontal = abs(velocityX) >= abs(velocityY) * FLICK_HORIZONTAL_RATIO
    val flick = horizontal && abs(velocityX) >= MIN_FLICK_SPEED && abs(travelX) >= MIN_FLICK_TRAVEL
    return if (flick) velocityX > 0f else x >= width / 2
}

internal fun verticalCarry(velocityY: Float) =
    (velocityY - velocityY.coerceIn(-VERTICAL_DEAD_ZONE, VERTICAL_DEAD_ZONE)) * CARRY_SECONDS

internal class BubbleFlight(distance: Float, speed: Float, remove: Boolean) {
    private val travelMs = if (remove) {
        DISMISS_MS
    } else {
        (BASE_MS + distance * MS_PER_DP).toLong().coerceAtMost(MAX_TRAVEL_MS)
    }
    private val reboundMs = if (remove || distance < MIN_REBOUND_TRAVEL) 0L else REBOUND_MS
    private val slope = (speed * travelMs / (MS_PER_SECOND * distance.coerceAtLeast(1f)))
        .coerceIn(if (speed > 0f) MIN_FORWARD_SLOPE else 0f, MAX_SLOPE)
    private val rebound = if (reboundMs == 0L) {
        0f
    } else {
        minOf(REBOUND_FRACTION, MAX_REBOUND / distance)
    }
    val duration = travelMs + reboundMs

    fun progress(fraction: Float): Float {
        val elapsed = fraction * duration
        if (elapsed >= travelMs && reboundMs > 0L) {
            val t = (elapsed - travelMs) / reboundMs
            val rest = 1f - t
            return 1f - rebound * REBOUND_NORMALIZATION * t * rest * rest
        }
        val t = elapsed / travelMs
        val rest = 1f - t
        val impact = if (reboundMs > 0L) IMPACT_SLOPE else 0f
        return t * (t * (SMOOTHSTEP_COEFFICIENT - 2f * t - impact * rest) + slope * rest * rest)
    }

    private companion object {
        const val DISMISS_MS = 90L
        const val BASE_MS = 78f
        const val MS_PER_DP = 0.12f
        const val MAX_TRAVEL_MS = 180L
        const val MS_PER_SECOND = 1000f
        const val MIN_FORWARD_SLOPE = 1.5f
        const val MAX_SLOPE = 2.5f
        const val SMOOTHSTEP_COEFFICIENT = 3f
        const val IMPACT_SLOPE = 0.3f
        const val MIN_REBOUND_TRAVEL = 12f
        const val REBOUND_MS = 112L
        const val REBOUND_FRACTION = 0.06f
        const val MAX_REBOUND = 5f
        const val REBOUND_NORMALIZATION = 6.75f
    }
}
