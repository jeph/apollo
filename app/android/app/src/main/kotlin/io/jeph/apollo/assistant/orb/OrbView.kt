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
    protected open val edge: OrbEdge? get() = null

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val seat = seat
        orb.edge = edge
        orb.draw(canvas, seat, drawingTime, frames, still = false, spot = seat)
    }

    override fun onVisibilityAggregated(isVisible: Boolean) {
        super.onVisibilityAggregated(isVisible)
        if (isVisible) invalidate() else frames.stop()
    }
}

internal class RestingOrbView(context: Context, attributes: AttributeSet) :
    OrbView(context, attributes) {
    override val orb = AssistantOrb(resources, BubbleOutfit(BubbleStyle.CLASSIC))
    var outfit by orb::outfit
    override val seat get() = OrbPlace(width / 2f, height / 2f, width * ORB_BODY_RATIO)
}
