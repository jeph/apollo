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
    private var lastFrame = 0L

    var level by motion::level
    var mirrored by motion::mirrored
    var mood
        get() = motion.mood
        set(value) {
            if (motion.mood != value) motion.mood = value
        }

    fun draw(canvas: Canvas, place: OrbPlace, now: Long, frames: FrameLoop) {
        val animate = painter.animated && frames.enabled
        if (animate) motion.advance(now - lastFrame) else motion.jumpToMood()
        lastFrame = now
        val side = place.diameter / ORB_BODY_RATIO
        canvas.withTranslation(place.centerX - side / 2, place.centerY - side / 2) {
            painter.draw(this, side, motion)
        }
        if (animate && !motion.settled) frames.next()
    }
}
