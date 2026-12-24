package io.jeph.apollo.assistant.orb

import android.content.res.Resources
import android.graphics.Canvas
import android.os.Build
import androidx.core.graphics.withTranslation
import io.jeph.apollo.overlay.FrameLoop

internal const val ORB_BODY_RATIO = 0.6f

internal interface OrbPainter {
    val animated: Boolean

    fun draw(canvas: Canvas, side: Float, motion: OrbMotion)
}

internal class AssistantOrb(resources: Resources) {
    private val motion = OrbMotion()
    private val painter = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        ShaderOrbPainter(resources)
    } else {
        GradientOrbPainter()
    }

    var level by motion::level
    var mirrored by motion::mirrored
    var mood
        get() = motion.mood
        set(value) {
            if (motion.mood != value) motion.mood = value
        }

    /** [spot] is where the bubble is on the screen, or null while something else moves it. */
    fun draw(
        canvas: Canvas,
        place: OrbPlace,
        now: Long,
        frames: FrameLoop,
        idle: OrbIdle,
        spot: OrbPlace?
    ) {
        val animate = painter.animated && frames.enabled
        motion.idle = if (frames.saving) OrbIdle.STILL else idle
        if (animate) motion.advance(now, spot) else motion.jumpToMood()
        val side = place.diameter / ORB_BODY_RATIO
        canvas.withTranslation(place.centerX - side / 2, place.centerY - side / 2) {
            painter.draw(this, side, motion)
        }
        if (animate) motion.nextFrameMs?.let(frames::next)
    }
}
