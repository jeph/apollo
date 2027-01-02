package io.jeph.apollo.assistant.orb

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.PorterDuff
import android.view.View
import android.view.animation.AnimationUtils
import io.flutter.view.TextureRegistry
import io.jeph.apollo.assistant.orb.pip.hat.HAT_REACH
import io.jeph.apollo.drawing.CanvasPen
import io.jeph.apollo.overlay.BUBBLE_DIAMETER
import io.jeph.apollo.overlay.FrameLoop
import kotlin.math.ceil

/** With room for a hat. Dart's `LivingBubble` has the same. */
private const val TILE_SHARE = 2f * HAT_REACH / BUBBLE_DIAMETER

// As large as Dart shows it, so that the picture stays sharp.
private const val DIAMETER = 52f

/** Draws a bubble for Flutter, which can then move it in the same frame as what is around it. */
internal class OrbTile(context: Context, textures: TextureRegistry, private val orb: AssistantOrb) {
    private val texture = textures.createSurfaceProducer()
    private val diameter = DIAMETER * context.resources.displayMetrics.density
    private val side = ceil(diameter * TILE_SHARE).toInt()
    private val seat = OrbPlace(side / 2f, side / 2f, diameter)

    /** Shows nothing, but has to be in the window to follow its frames. */
    val view: View = object : View(context) {
        override fun onVisibilityAggregated(isVisible: Boolean) {
            super.onVisibilityAggregated(isVisible)
            if (isVisible) redraw() else frames.stop()
        }
    }

    // Drawn without the window, which would otherwise redraw itself once more for every frame.
    private val frames = FrameLoop(view, ::animate)
    private val pen = CanvasPen()
    private val onFrame = Runnable(::animate)
    val id get() = texture.id()
    private var spot: OrbPlace? = null
    var live = false
        set(value) {
            if (field == value) return
            field = value
            spot = null
            if (value) redraw() else frames.stop()
        }

    init {
        texture.setSize(side, side)
        texture.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() = redraw()
        })
    }

    /** Also wakes a bubble that has come to rest. */
    fun redraw() {
        frames.stop()
        view.removeCallbacks(onFrame)
        view.postOnAnimation(onFrame)
    }

    fun touch() {
        orb.touch()
        redraw()
    }

    /** [place] is where the bubble is on the screen, on its way to its seat. */
    fun fly(place: OrbPlace) {
        spot = place
        redraw()
    }

    /** The sheet may have moved since the landing, which must not look like another flight. */
    fun endFlight() {
        spot = null
        redraw()
    }

    private fun animate() {
        if (!live) return
        orb.edge = null
        val now = AnimationUtils.currentAnimationTimeMillis()
        draw {
            orb.draw(pen.on(it), seat, now, frames, still = orb.live?.isSilent == true, spot = spot)
                ?.let(frames::next)
        }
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
