package io.jeph.apollo.assistant.orb

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.PorterDuff
import android.view.View
import io.flutter.view.TextureRegistry
import io.jeph.apollo.overlay.FrameLoop
import kotlin.math.ceil

/** Draws a bubble for Flutter, which can then move it in the same frame as what is around it. */
internal class OrbTile(
    context: Context,
    textures: TextureRegistry,
    private val orb: AssistantOrb,
    diameter: Float
) {
    private val texture = textures.createSurfaceProducer()
    private val side = ceil(diameter / ORB_BODY_RATIO).toInt()
    private val seat = OrbPlace(side / 2f, side / 2f, diameter)

    /** Draws nothing itself, but has to be in the window to follow its frames. */
    val view = object : View(context) {
        val frames = FrameLoop(this)

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            if (live) draw { orb.draw(it, seat, drawingTime, frames, OrbIdle.ROLLING) }
        }
    }
    val id get() = texture.id()
    var live = false
        set(value) {
            if (field == value) return
            field = value
            if (value) view.invalidate() else view.frames.stop()
        }

    init {
        texture.setSize(side, side)
        texture.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() = view.invalidate()
        })
    }

    fun clear() {
        live = false
        draw {}
    }

    fun release() {
        live = false
        texture.release()
    }

    private fun draw(picture: (Canvas) -> Unit) {
        val surface = texture.surface
        val canvas = surface.lockHardwareCanvas()
        canvas.drawColor(Color.TRANSPARENT, PorterDuff.Mode.CLEAR)
        picture(canvas)
        surface.unlockCanvasAndPost(canvas)
    }
}
