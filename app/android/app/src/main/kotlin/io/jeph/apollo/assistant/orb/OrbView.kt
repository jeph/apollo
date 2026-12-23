package io.jeph.apollo.assistant.orb

import android.content.Context
import android.graphics.Canvas
import android.util.AttributeSet
import android.view.View
import io.jeph.apollo.overlay.FrameLoop

internal abstract class OrbView(context: Context, attributes: AttributeSet? = null) :
    View(context, attributes) {
    private val frames = FrameLoop(this)
    protected abstract val orb: AssistantOrb
    protected abstract val seat: OrbPlace

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        orb.draw(canvas, seat, drawingTime, frames)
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

internal class RestingOrbView(context: Context, attributes: AttributeSet) :
    OrbView(context, attributes) {
    override val orb = AssistantOrb(resources)
    override val seat get() = OrbPlace(width / 2f, height / 2f, width * ORB_BODY_RATIO)
}
