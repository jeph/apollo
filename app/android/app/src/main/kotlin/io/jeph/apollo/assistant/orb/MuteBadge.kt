package io.jeph.apollo.assistant.orb

import android.content.res.Resources
import android.graphics.Canvas
import android.graphics.Paint
import androidx.core.content.res.ResourcesCompat
import androidx.core.graphics.withTranslation
import io.jeph.apollo.R

private const val DISC_COLOR = 0xff1e1e2e.toInt()
private const val OPAQUE = 255
private const val ICON_SHARE = 0.56f
private const val RING_COLOR = 0xffcba6f7.toInt()
private const val RING_SHARE = 0.07f

/** A small sign that the user is muted. */
internal class MuteBadge(resources: Resources) {
    private val disc = Paint(Paint.ANTI_ALIAS_FLAG)
    private val icon by lazy {
        requireNotNull(ResourcesCompat.getDrawable(resources, R.drawable.ic_microphone_off, null))
            .mutate()
    }

    /** Fills the [place]. */
    fun draw(canvas: Canvas, place: OrbPlace, strength: Float) {
        val alpha = (strength * OPAQUE).toInt()
        val radius = place.diameter / 2
        val inside = radius * (1 - 2 * RING_SHARE)
        val half = (inside * ICON_SHARE).toInt()
        icon.alpha = alpha
        icon.setBounds(-half, -half, half, half)
        canvas.withTranslation(place.centerX, place.centerY) {
            drawDisc(radius, RING_COLOR, alpha)
            drawDisc(inside, DISC_COLOR, alpha)
            icon.draw(this)
        }
    }

    private fun Canvas.drawDisc(radius: Float, color: Int, alpha: Int) {
        disc.color = color
        disc.alpha = alpha
        drawCircle(0f, 0f, radius, disc)
    }
}
