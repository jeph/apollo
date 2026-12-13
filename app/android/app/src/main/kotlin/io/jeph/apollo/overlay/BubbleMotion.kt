package io.jeph.apollo.overlay

import kotlin.math.abs

internal const val BUBBLE_DIAMETER = 64
internal const val BUBBLE_RADIUS = BUBBLE_DIAMETER / 2
internal const val DOCK_INSET = BUBBLE_RADIUS + 10
private const val EDGE_OVERHANG = 5

internal fun dockX(width: Int, density: Float, rightEdge: Boolean): Float {
    val center = (BUBBLE_RADIUS - EDGE_OVERHANG) * density
    return if (rightEdge) width - center else center
}

internal fun stackOffset(index: Int, rightEdge: Boolean) =
    (index + 1) * if (rightEdge) 5f else -5f

internal fun dockY(height: Int, inset: Float, position: Float) =
    inset + (height - inset * 2) * position

internal fun dockOnRight(
    x: Float,
    width: Float,
    travelX: Float,
    velocityX: Float,
    velocityY: Float,
): Boolean {
    val horizontal = abs(velocityX) >= abs(velocityY) * 0.8f
    val flick = horizontal && abs(velocityX) >= 320f && abs(travelX) >= 12f
    return if (flick) velocityX > 0f else x >= width / 2
}

internal fun verticalCarry(velocityY: Float) =
    (velocityY - velocityY.coerceIn(-220f, 220f)) * 0.22f

internal class BubbleFlight(distance: Float, speed: Float, remove: Boolean) {
    private val travelMs = if (remove) 90L else (78f + distance * 0.12f).toLong().coerceAtMost(180L)
    private val reboundMs = if (remove || distance < 12f) 0L else 112L
    private val slope = (speed * travelMs / (1000f * distance.coerceAtLeast(1f)))
        .coerceIn(if (speed > 0f) 1.5f else 0f, 2.5f)
    private val rebound = if (reboundMs == 0L) 0f else minOf(0.06f, 5f / distance)
    val duration = travelMs + reboundMs

    fun progress(fraction: Float): Float {
        val elapsed = fraction * duration
        if (elapsed >= travelMs && reboundMs > 0L) {
            val t = (elapsed - travelMs) / reboundMs
            val rest = 1f - t
            return 1f - rebound * 6.75f * t * rest * rest
        }
        val t = elapsed / travelMs
        val rest = 1f - t
        val impact = if (reboundMs > 0L) 0.3f else 0f
        return t * (t * (3f - 2f * t - impact * rest) + slope * rest * rest)
    }
}
