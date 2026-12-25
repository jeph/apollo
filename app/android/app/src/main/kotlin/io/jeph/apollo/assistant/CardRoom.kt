package io.jeph.apollo.assistant

import io.jeph.apollo.overlay.BUBBLE_DIAMETER
import kotlin.math.roundToInt

private const val MAX_WIDTH = 320
private const val LEAST_MAX_HEIGHT = 480
private const val MAX_HEIGHT_SHARE = 0.75f
private const val MARGIN = 8

/** The room beside the bubble in an area of the screen, in whole pixels so that sums are exact. */
internal data class CardRoom(
    private val areaWidth: Int,
    private val areaHeight: Int,
    private val density: Float
) {
    private val margin = pixels(MARGIN)
    private val bubbleWidth = pixels(BUBBLE_DIAMETER)
    val width = pixels(MAX_WIDTH).coerceAtMost(areaWidth - bubbleWidth - 2 * margin)
    val maxHeight = (areaHeight * MAX_HEIGHT_SHARE).roundToInt()
        .coerceAtLeast(pixels(LEAST_MAX_HEIGHT))
        .coerceAtMost(areaHeight - 2 * margin)

    fun left(onRight: Boolean, width: Int = this.width) =
        if (onRight) areaWidth - bubbleWidth - margin - width else bubbleWidth + margin

    /** As close to [wanted] as a card of this [height] fits, which is [maxHeight] at most. */
    fun top(wanted: Int, height: Int) = wanted.coerceIn(margin, areaHeight - margin - height)

    private fun pixels(dp: Int) = (dp * density).roundToInt()
}
