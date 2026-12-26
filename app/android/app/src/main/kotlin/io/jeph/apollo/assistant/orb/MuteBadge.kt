package io.jeph.apollo.assistant.orb

import android.content.res.Resources
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import androidx.core.content.res.ResourcesCompat
import androidx.core.graphics.withTranslation
import io.jeph.apollo.R

private const val DISC_COLOR = 0xff1e1e2e.toInt()
private const val DISC_ALPHA = 0.8f
internal const val MUTE_DISC_SHARE = 0.5f
private const val ICON_SHARE = 0.28f

internal class MuteBadge(resources: Resources) {
    private val disc = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = DISC_COLOR }
    private val icon by lazy {
        requireNotNull(ResourcesCompat.getDrawable(resources, R.drawable.ic_microphone_off, null))
            .mutate()
    }

    fun draw(canvas: Canvas, place: OrbPlace, strength: Float) {
        val alpha = (strength * Color.alpha(DISC_COLOR)).toInt()
        val half = (place.diameter * ICON_SHARE / 2).toInt()
        disc.alpha = (alpha * DISC_ALPHA).toInt()
        icon.alpha = alpha
        icon.setBounds(-half, -half, half, half)
        canvas.withTranslation(place.centerX, place.centerY) {
            drawCircle(0f, 0f, place.diameter * MUTE_DISC_SHARE / 2, disc)
            icon.draw(this)
        }
    }
}
