package io.jeph.apollo.assistant.orb

import android.content.res.Resources
import android.graphics.Canvas
import android.graphics.Paint
import androidx.core.content.res.ResourcesCompat
import androidx.core.graphics.withTranslation
import io.jeph.apollo.R

private const val DISC_COLOR = 0xff1e1e2e.toInt()
private const val DISC_ALPHA = 0.8f
private const val OPAQUE = 255
private const val DISC_SHARE = 0.5f
private const val ICON_SHARE = 0.56f
private const val RING_COLOR = 0xffcba6f7.toInt()
private const val RING_SHARE = 0.07f

internal class MuteBadge(resources: Resources) {
    private val disc = Paint(Paint.ANTI_ALIAS_FLAG)
    private val icon by lazy {
        requireNotNull(ResourcesCompat.getDrawable(resources, R.drawable.ic_microphone_off, null))
            .mutate()
    }

    /** In the middle of the bubble at [place]. */
    fun draw(canvas: Canvas, place: OrbPlace, strength: Float) =
        draw(canvas, place.copy(diameter = place.diameter * DISC_SHARE), strength, DISC_ALPHA)

    /** A small sign that fills [place], and leaves the bubble in sight. */
    fun drawSign(canvas: Canvas, place: OrbPlace, strength: Float) {
        disc.color = RING_COLOR
        disc.alpha = (strength * OPAQUE).toInt()
        canvas.drawCircle(place.centerX, place.centerY, place.diameter / 2, disc)
        val inside = place.copy(diameter = place.diameter * (1 - 2 * RING_SHARE))
        draw(canvas, inside, strength, discAlpha = 1f)
    }

    private fun draw(canvas: Canvas, place: OrbPlace, strength: Float, discAlpha: Float) {
        val half = (place.diameter * ICON_SHARE / 2).toInt()
        disc.color = DISC_COLOR
        disc.alpha = (strength * discAlpha * OPAQUE).toInt()
        icon.alpha = (strength * OPAQUE).toInt()
        icon.setBounds(-half, -half, half, half)
        canvas.withTranslation(place.centerX, place.centerY) {
            drawCircle(0f, 0f, place.diameter / 2, disc)
            icon.draw(this)
        }
    }
}
