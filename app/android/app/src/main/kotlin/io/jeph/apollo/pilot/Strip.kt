package io.jeph.apollo.pilot

import android.graphics.Bitmap
import io.jeph.apollo.control.ScreenArea
import java.nio.ByteBuffer

private const val BYTE = 0xFF
private const val RED_BITS = 16
private const val GREEN_BITS = 8
private const val DARKEST = 16f
private const val COLORLESS = 128f
private const val ROUNDING = 0.5f

// ITU-R BT.601 with the narrow range, like WebRTC's own conversion.
private val LUMA = floatArrayOf(0.256788f, 0.504129f, 0.097906f)
private val BLUENESS = floatArrayOf(-0.148223f, -0.290993f, 0.439216f)
private val REDNESS = floatArrayOf(0.439216f, -0.367788f, -0.071427f)

/** One color channel of a video picture, whose rows start [stride] bytes apart. */
internal class ColorPlane(val bytes: ByteBuffer, val stride: Int)

internal class VideoPicture(
    val width: Int,
    val height: Int,
    val y: ColorPlane,
    val u: ColorPlane,
    val v: ColorPlane
)

/** What Skydive sees at the [area] of its picture instead of Apollo. */
internal class Cover(val area: ScreenArea, val bitmap: Bitmap) {
    /** The same for a picture that isn't in graphics memory. */
    val strip by lazy { Strip(area, bitmap.pixels()) }
}

internal fun Bitmap.pixels() = IntArray(width * height)
    .also { getPixels(it, 0, width, 0, 0, width, height) }

/** Part of a video picture. The [pixels] fill the [area], whose edges have to be even. */
internal class Strip(private val area: ScreenArea, private val pixels: IntArray) {
    private val halved = ScreenArea(area.left / 2, area.top / 2, area.right / 2, area.bottom / 2)
    private val y = ByteArray(pixels.size) { (DARKEST + pixels[it].mix(LUMA)).toRoundedByte() }
    private val u = color(BLUENESS)
    private val v = color(REDNESS)

    fun cover(picture: VideoPicture) {
        if (area.right > picture.width || area.bottom > picture.height) return
        y.copyTo(picture.y, area)
        u.copyTo(picture.u, halved)
        v.copyTo(picture.v, halved)
    }

    private fun color(weights: FloatArray) = ByteArray(halved.size.toInt()) { index ->
        val left = index % halved.width * 2
        val top = index / halved.width * 2 * area.width
        val corners = intArrayOf(left, left + 1, left + area.width, left + area.width + 1)
        val sum = corners.fold(0f) { sum, corner -> sum + pixels[top + corner].mix(weights) }
        (COLORLESS + sum / corners.size).toRoundedByte()
    }
}

private fun Int.mix(weights: FloatArray) = (this shr RED_BITS and BYTE) * weights[0] +
    (this shr GREEN_BITS and BYTE) * weights[1] + (this and BYTE) * weights[2]

private fun Float.toRoundedByte() = (this + ROUNDING).toInt().toByte()

private fun ByteArray.copyTo(plane: ColorPlane, area: ScreenArea) {
    val target = plane.bytes.duplicate()
    repeat(area.height) { row ->
        target.position((area.top + row) * plane.stride + area.left)
        target.put(this, row * area.width, area.width)
    }
}
