package io.jeph.apollo.control

import android.view.RoundedCorner
import android.view.WindowInsets

private val CORNERS = listOf(
    RoundedCorner.POSITION_TOP_LEFT,
    RoundedCorner.POSITION_TOP_RIGHT,
    RoundedCorner.POSITION_BOTTOM_RIGHT,
    RoundedCorner.POSITION_BOTTOM_LEFT
)

/** Of the glass, in the order in which a path takes them. */
internal fun WindowInsets?.cornerRadii(): FloatArray = CORNERS
    .map { this?.getRoundedCorner(it)?.radius?.toFloat() ?: 0f }
    .flatMap { listOf(it, it) }
    .toFloatArray()
