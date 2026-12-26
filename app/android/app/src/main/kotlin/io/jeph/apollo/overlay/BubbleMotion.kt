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
