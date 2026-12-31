package io.jeph.apollo.pilot

import android.graphics.Color
import androidx.core.graphics.ColorUtils
import androidx.core.graphics.toColorInt

private const val BRIGHT = 0.5
private const val MARKER_ALPHA = 0x80
private val LIGHT_PLATTER = 0xf2ffffff.toInt()
private val DARK_PLATTER = 0xe61e1e2e.toInt()
private const val OPAQUE = 0xff
private val RGB = Regex("#[0-9a-fA-F]{6}")
private val RGBA = Regex("#([0-9a-fA-F]{6})([0-9a-fA-F]{2})")

// Skydive's own palette. "primary" and "secondary" follow what they are written on.
private val PALETTE = mapOf(
    "black" to 0xff000000.toInt(),
    "blue" to 0xff0a6cff.toInt(),
    "cyan" to 0xff0891b2.toInt(),
    "gray" to 0xff6b7280.toInt(),
    "green" to 0xff15803d.toInt(),
    "orange" to 0xffea580c.toInt(),
    "purple" to 0xff7c3aed.toInt(),
    "red" to 0xffdc2626.toInt(),
    "white" to 0xffffffff.toInt(),
    "yellow" to 0xfffacc15.toInt()
)

internal fun inkColor(name: String?): Int? {
    val rgba = name?.let(RGBA::matchEntire)?.destructured
    return when {
        name == null -> null
        rgba != null -> rgba.let { (color, alpha) -> "#$alpha$color".toColorInt() }
        RGB.matches(name) -> name.toColorInt()
        else -> PALETTE[name]
    }
}

internal fun markerColor(name: String): Int =
    ColorUtils.setAlphaComponent(inkColor(name) ?: Color.YELLOW, MARKER_ALPHA)

/** The color of a text and of what lies behind it, which Skydive leaves to the app. */
internal data class TextColors(val text: Int, val ground: Int)

internal fun textColors(color: String?, ground: String?): TextColors {
    val named = inkColor(color)
    val behind = inkColor(ground)
        ?: if (named != null && named.isBright) DARK_PLATTER else LIGHT_PLATTER
    return TextColors(named ?: if (behind.isBright) Color.BLACK else Color.WHITE, behind)
}

private val Int.isBright
    get() = ColorUtils.calculateLuminance(ColorUtils.setAlphaComponent(this, OPAQUE)) > BRIGHT
