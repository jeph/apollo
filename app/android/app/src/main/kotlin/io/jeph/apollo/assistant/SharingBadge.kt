package io.jeph.apollo.assistant

import android.content.res.Resources
import android.graphics.Canvas
import android.graphics.Paint
import androidx.core.content.res.ResourcesCompat
import androidx.core.graphics.withTranslation
import io.jeph.apollo.R
import kotlin.math.roundToInt

private const val OFFSET = 22
private const val RADIUS = 14
private const val EDGE = 2
private const val ICON_SIZE = 17
private const val FILL_COLOR = 0xffcba6f7.toInt()
private const val EDGE_COLOR = 0xff1e1e2e.toInt()
private const val INK_COLOR = 0xff11111b.toInt()

/** Marks a bubble whose call sees the screen, on the side that the screen's edge doesn't cut off. */
internal class SharingBadge(resources: Resources) {
    private val density = resources.displayMetrics.density
    private val offset = OFFSET * density
    private val radius = RADIUS * density
    private val inside = (RADIUS - EDGE) * density
    private val disc = Paint(Paint.ANTI_ALIAS_FLAG)
    private val icon by lazy {
        requireNotNull(ResourcesCompat.getDrawable(resources, R.drawable.ic_share_screen, null))
            .mutate()
            .apply {
                val half = (ICON_SIZE * density / 2).roundToInt()
                setBounds(-half, -half, half, half)
                setTint(INK_COLOR)
            }
    }

    /** Draws in pixels, with the centre of the bubble at the origin. */
    fun draw(canvas: Canvas, onRight: Boolean) {
        canvas.withTranslation(if (onRight) -offset else offset, offset) {
            disc.color = EDGE_COLOR
            drawCircle(0f, 0f, radius, disc)
            disc.color = FILL_COLOR
            drawCircle(0f, 0f, inside, disc)
            icon.draw(this)
        }
    }
}
