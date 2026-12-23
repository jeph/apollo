package io.jeph.apollo.assistant.orb

import kotlin.math.hypot

internal data class OrbPlace(val centerX: Float, val centerY: Float, val diameter: Float) {
    fun contains(x: Float, y: Float) = hypot(x - centerX, y - centerY) <= diameter / 2
}
