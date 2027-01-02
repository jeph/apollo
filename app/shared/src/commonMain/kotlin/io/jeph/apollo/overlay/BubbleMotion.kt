package io.jeph.apollo.overlay

import kotlin.math.abs
import kotlin.math.round

fun dockX(width: Float, density: Float, rightEdge: Boolean): Float {
    val center = (BUBBLE_RADIUS - EDGE_OVERHANG) * density
    return if (rightEdge) width - center else center
}

fun exceedsSlop(dx: Float, dy: Float, slop: Int) = dx * dx + dy * dy > slop * slop

// A window can only start on a whole pixel, and a bubble flying to it has to end up right there.
fun dockY(height: Float, inset: Float, position: Float) =
    inset + round((height - inset * 2) * position)

internal fun clearPosition(position: Float, other: Float, spacing: Float): Float {
    if (abs(position - other) >= spacing) return position
    val above = other - spacing
    val below = other + spacing
    val upward = (position < other && above >= 0f) || below > 1f
    return if (upward) above.coerceAtLeast(0f) else below
}
