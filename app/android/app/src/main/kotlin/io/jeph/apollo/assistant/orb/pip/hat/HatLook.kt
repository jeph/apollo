package io.jeph.apollo.assistant.orb.pip.hat

import kotlin.math.abs

/** The picture of a hat as far as it can change. */
internal class HatLook {
    private val values = FloatArray(LOOK_SIZE)
    private var isKnown = false

    /** Whether [hat] looks different from what this was, which it then is. */
    fun follow(hat: HatMotion): Boolean {
        if (isKnown && !differs(hat)) return false
        isKnown = true
        var at = 0
        hat.forEachValue { values[at++] = it }
        return true
    }

    private fun differs(hat: HatMotion): Boolean {
        var at = 0
        var most = 0f
        hat.forEachValue { most = maxOf(most, abs(it - values[at++])) }
        return most > SAME
    }

    private inline fun HatMotion.forEachValue(action: (Float) -> Unit) {
        turn.columns.forEach(action)
        shape.knots.forEach(action)
        action(sway.x)
        action(sway.y)
        action(sway.z)
        action(spin)
        action(pose.x)
        action(pose.y)
        action(pose.z)
        action(pose.size)
        action(pose.wide)
        action(pose.tall)
    }
}

/** In radii of the head. It is about a quarter of a pixel, which nobody sees. */
private const val SAME = 0.003f
private const val LOOK_SIZE = 9 + KNOT_VALUES + 4 + 6
