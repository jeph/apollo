package io.jeph.apollo.pilot

import android.content.Context
import android.content.Intent
import android.media.projection.MediaProjection
import android.util.Log
import org.webrtc.CapturerObserver
import org.webrtc.EglBase
import org.webrtc.ScreenCapturerAndroid
import org.webrtc.SurfaceTextureHelper

private const val TAG = "ScreenShare"

/** Pictures of the display, but none before [show]. Tells its [listener] on any thread. */
internal class ScreenShare(
    private val context: Context,
    egl: EglBase,
    to: CapturerObserver,
    private val listener: Listener
) {
    interface Listener {
        /** Android or the user ended it. */
        fun screenGone()
    }

    private val texture = SurfaceTextureHelper.create("Pilot screen", egl.eglBaseContext)
    private val frames = ScreenFrames(
        to,
        texture.handler,
        FallbackPainter(GraphicsPainter(texture.handler), ProcessorPainter())
    )
    private var capturer: ScreenCapturerAndroid? = null

    /** Returns false if Android refuses after all. */
    fun start(consent: Intent, picture: PictureFrame, framesPerSecond: Int): Boolean {
        val capturer = ScreenCapturerAndroid(
            consent,
            object : MediaProjection.Callback() {
                override fun onStop() = listener.screenGone()
            }
        )
        this.capturer = capturer
        capturer.initialize(texture, context, frames)
        return try {
            capturer.startCapture(picture.width, picture.height, framesPerSecond)
            true
        } catch (refusal: SecurityException) {
            Log.w(TAG, "Android doesn't share the screen", refusal)
            false
        }
    }

    fun show() = frames.begin()

    /** Sends a picture soon, even if nothing changes. */
    fun await() = frames.await()

    fun close() {
        capturer?.stopCapture()
        capturer?.dispose()
        texture.dispose()
    }
}
