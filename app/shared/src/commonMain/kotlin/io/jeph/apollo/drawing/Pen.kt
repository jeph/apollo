package io.jeph.apollo.drawing

import kotlin.math.PI

/** Where a [Pen] draws, in pixels with y pointing down. */
interface Place {
    /** Keeps how the steps are moved, scaled and turned until [restore]. */
    fun save()

    fun restore()

    fun translate(x: Float, y: Float)

    fun scale(x: Float, y: Float)

    /** Clockwise. */
    fun rotate(degrees: Float)
}

/** Draws one step after the other, with smoothed edges. Colours are ARGB. */
interface Pen : Place {
    fun rectangle(left: Float, top: Float, right: Float, bottom: Float, color: Int)

    fun rectangle(left: Float, top: Float, right: Float, bottom: Float, gradient: Gradient)

    /** Around 0. */
    fun circle(radius: Float, color: Int)

    /** Around 0. */
    fun circle(radius: Float, gradient: Gradient)

    /**
     * Fills the [path], and with a [spread] also a round line that wide along its edge, half of it
     * outside. Only what is opaque may spread.
     */
    fun shape(path: Path, color: Int, spread: Float = 0f)

    fun shape(path: Path, gradient: Gradient, spread: Float = 0f)

    /** Around 0 and [side] wide and high. */
    fun icon(icon: Icon, side: Int, color: Int)
}

inline fun Pen.saved(crossinline steps: Pen.() -> Unit) {
    save()
    steps()
    restore()
}

/** What a [Pen] can use again in every frame. Make it once, because that takes longer. */
interface Studio {
    fun path(build: PathBuilder.() -> Unit): Path

    /** A drawing in a square of [side], along a path with round ends and corners. */
    fun icon(side: Float, lineWidth: Float, build: PathBuilder.() -> Unit): Icon

    /** From one point to another, and the same colour beyond them. */
    fun linear(fromX: Float, fromY: Float, toX: Float, toY: Float, from: Int, to: Int): Gradient

    /** From the middle at 0 to the [radius], and the same colour beyond it. */
    fun radial(radius: Float, from: Int, to: Int): Gradient
}

interface Path

/**
 * From one colour to another, blended premultiplied. Towards nothing, let it end at the same colour
 * with no opacity, because Flutter blends another way.
 */
interface Gradient

interface Icon

interface PathBuilder {
    fun moveTo(x: Float, y: Float)

    fun lineTo(x: Float, y: Float)

    fun quadTo(x1: Float, y1: Float, x: Float, y: Float)

    /** An arc that bends towards the first point, more so with a larger [weight]. */
    fun conicTo(x1: Float, y1: Float, x: Float, y: Float, weight: Float)

    fun close()
}

/** Replaces the opacity of a [color]. */
internal fun faded(color: Int, opacity: Float) =
    (color and RGB) or ((opacity.coerceIn(0f, 1f) * OPAQUE).toInt() shl ALPHA_SHIFT)

internal fun degrees(radians: Float) = (radians * (HALF_TURN / PI)).toFloat()

private const val RGB = 0xFFFFFF
private const val OPAQUE = 255
private const val ALPHA_SHIFT = 24
private const val HALF_TURN = 180.0
