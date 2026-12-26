package io.jeph.apollo.assistant

import android.content.res.Resources
import android.graphics.Canvas
import android.graphics.Paint
import androidx.core.content.res.ResourcesCompat
import androidx.core.graphics.withTranslation
import io.jeph.apollo.R
import io.jeph.apollo.assistant.orb.BadgePlace
import kotlin.math.roundToInt

private const val EDGE = 2
private const val ICON_SHARE = 0.6f
private const val FILL_COLOR = 0xffcba6f7.toInt()
private const val EDGE_COLOR = 0xff1e1e2e.toInt()
private const val INK_COLOR = 0xff11111b.toInt()

/** Marks a bubble whose call sees the screen. */
internal class SharingBadge(resources: Resources) {
    private val density = resources.displayMetrics.density
    private val disc = Paint(Paint.ANTI_ALIAS_FLAG)
    private val icon by lazy {
        requireNotNull(ResourcesCompat.getDrawable(resources, R.drawable.ic_share_screen, null))
            .mutate()
            .apply { setTint(INK_COLOR) }
    }

    /** Draws in pixels, with the centre of the bubble at the origin. */
    fun draw(canvas: Canvas, place: BadgePlace, onRight: Boolean) {
        val radius = place.radius * density
        val half = (radius * ICON_SHARE).roundToInt()
        icon.setBounds(-half, -half, half, half)
        val x = place.x * density
        canvas.withTranslation(if (onRight) x else -x, place.y * density) {
            disc.color = EDGE_COLOR
            drawCircle(0f, 0f, radius, disc)
            disc.color = FILL_COLOR
            drawCircle(0f, 0f, radius - EDGE * density, disc)
            icon.draw(this)
        }
    }
}
