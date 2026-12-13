package io.jeph.apollo.overlay

import kotlin.math.abs

internal const val DOCK_INSET = 38

internal fun dockX(width: Int, inset: Float, rightEdge: Boolean) =
    if (rightEdge) width - inset else inset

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
