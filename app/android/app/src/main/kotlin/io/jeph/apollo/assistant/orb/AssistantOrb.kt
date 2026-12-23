package io.jeph.apollo.assistant.orb

import android.content.Context
import android.graphics.Canvas
import android.os.Build
import android.view.View
import androidx.core.graphics.withTranslation
import io.jeph.apollo.overlay.FrameLoop

internal const val ORB_BODY_RATIO = 0.6f

internal interface OrbPainter {
    val animated: Boolean

    fun draw(canvas: Canvas, side: Float, motion: OrbMotion)
}

internal class AssistantOrb(context: Context) : View(context) {
    private val motion = OrbMotion()
    private val frames = FrameLoop(this)
    private val painter = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        ShaderOrbPainter(resources)
    } else {
        GradientOrbPainter()
    }
    private var lastFrame = 0L

    var level by motion::level
    var mood
        get() = motion.mood
        set(value) {
            if (motion.mood == value) return
            motion.mood = value
            invalidate()
        }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val animate = painter.animated && frames.enabled
        if (animate) motion.advance(drawingTime - lastFrame) else motion.jumpToMood()
        lastFrame = drawingTime
        val side = minOf(width, height).toFloat()
        canvas.withTranslation((width - side) / 2, (height - side) / 2) {
            painter.draw(this, side, motion)
        }
        if (animate && !motion.settled) frames.next()
    }

    override fun onScreenStateChanged(screenState: Int) {
        super.onScreenStateChanged(screenState)
        frames.screenChanged(screenState)
    }

    override fun onVisibilityAggregated(isVisible: Boolean) {
        super.onVisibilityAggregated(isVisible)
        if (isVisible) invalidate() else frames.stop()
    }

    override fun onDetachedFromWindow() {
        frames.detached()
        super.onDetachedFromWindow()
    }
}
