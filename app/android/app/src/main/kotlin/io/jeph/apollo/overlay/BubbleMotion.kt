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
    val horizontal = abs(velocityX) > abs(velocityY)
    val flick = horizontal && abs(velocityX) >= 650f && abs(travelX) >= 24f
    return if (flick) velocityX > 0f else x >= width / 2
}
