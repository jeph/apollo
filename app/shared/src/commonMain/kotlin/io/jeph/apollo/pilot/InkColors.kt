package io.jeph.apollo.pilot

import kotlin.math.pow

private const val BRIGHT = 0.5
private const val MARKER_ALPHA = 0x80
private const val YELLOW = 0xffffff00.toInt()
private const val BLACK = 0xff000000.toInt()
private const val WHITE = 0xffffffff.toInt()
private const val LIGHT_PLATTER = 0xf2ffffff.toInt()
private const val DARK_PLATTER = 0xe61e1e2e.toInt()
private const val OPAQUE = 0xff
private const val ONLY_COLOR = 0xffffff
private const val ALPHA_BITS = 24
private const val HEX = 16
private const val SRGB_LINEAR_UNTIL = 0.04045
private const val SRGB_SLOPE = 12.92
private const val SRGB_OFFSET = 0.055
private const val SRGB_GAMMA = 2.4

/** At which bit red, green and blue start, and how much each adds to the brightness. */
private val LUMINANCE = listOf(16 to 0.2126, 8 to 0.7152, 0 to 0.0722)
private val RGB = Regex("#([0-9a-fA-F]{6})([0-9a-fA-F]{2})?")

// Skydive's own palette. "primary" and "secondary" follow what they are written on.
private val PALETTE = mapOf(
    "black" to BLACK,
    "blue" to 0xff0a6cff.toInt(),
    "cyan" to 0xff0891b2.toInt(),
    "gray" to 0xff6b7280.toInt(),
    "green" to 0xff15803d.toInt(),
    "orange" to 0xffea580c.toInt(),
    "purple" to 0xff7c3aed.toInt(),
    "red" to 0xffdc2626.toInt(),
    "white" to WHITE,
    "yellow" to 0xfffacc15.toInt()
)

/** All colors are ARGB. */
fun inkColor(name: String?): Int? {
    val (color, alpha) = name?.let(RGB::matchEntire)?.destructured ?: return PALETTE[name]
    return color.toInt(HEX).withAlpha(if (alpha.isEmpty()) OPAQUE else alpha.toInt(HEX))
}

fun markerColor(name: String): Int = (inkColor(name) ?: YELLOW).withAlpha(MARKER_ALPHA)

/** The color of a text and of what lies behind it, which Skydive leaves to the app. */
data class TextColors(val text: Int, val ground: Int)

fun textColors(color: String?, ground: String?): TextColors {
    val named = inkColor(color)
    val behind = inkColor(ground)
        ?: if (named != null && named.isBright) DARK_PLATTER else LIGHT_PLATTER
    return TextColors(named ?: if (behind.isBright) BLACK else WHITE, behind)
}

private fun Int.withAlpha(alpha: Int) = (this and ONLY_COLOR) or (alpha shl ALPHA_BITS)

private val Int.isBright
    get() = LUMINANCE.sumOf { (bits, share) -> (this shr bits and OPAQUE).luminance * share } >
        BRIGHT

/** What light a value of sRGB stands for, from 0 to 1. */
private val Int.luminance: Double
    get() {
        val value = toDouble() / OPAQUE
        return if (value < SRGB_LINEAR_UNTIL) {
            value / SRGB_SLOPE
        } else {
            ((value + SRGB_OFFSET) / (1 + SRGB_OFFSET)).pow(SRGB_GAMMA)
        }
    }
