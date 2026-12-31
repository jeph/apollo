package io.jeph.apollo.pilot

import android.graphics.Matrix
import android.os.Handler
import android.os.SystemClock
import org.webrtc.CapturerObserver
import org.webrtc.TextureBufferImpl
import org.webrtc.VideoFrame

/**
 * Android only sends a picture when the screen changes, but Skydive waits for the next one before
 * it goes on. This repeats the latest picture while nothing changes, and skips some while much
 * does. Runs on the thread of [handler], which has to be the capturer's.
 */
internal class ScreenFrames(
    private val to: CapturerObserver,
    private val handler: Handler,
    private val painter: ScreenPainter,
    private val onChange: () -> Unit
) : CapturerObserver {
    private val times = SendTimes()
    private val tick = Runnable(::send)
    private var covers = emptyList<Cover>()

    /** Android's texture, which always holds the latest picture. */
    private var screen: VideoFrame.TextureBuffer? = null
    private var painted: VideoFrame.Buffer? = null
    private var isOutdated = false

    /** From now on these go over every picture. On any thread. */
    fun cover(covers: List<Cover>) {
        handler.post {
            if (this.covers == covers) return@post
            this.covers = covers
            changed()
        }
    }

    /** Skydive waits for the next picture. On any thread. */
    fun await() {
        handler.post {
            times.awaited(SystemClock.uptimeMillis())
            schedule()
        }
    }

    override fun onCapturerStarted(success: Boolean) = to.onCapturerStarted(success)

    override fun onCapturerStopped() {
        handler.removeCallbacks(tick)
        screen = null
        painted?.release()
        painted = null
        painter.close()
        to.onCapturerStopped()
    }

    override fun onFrameCaptured(frame: VideoFrame) {
        screen = (frame.buffer as TextureBufferImpl).lasting()
        onChange()
        changed()
    }

    private fun changed() {
        isOutdated = true
        times.changed(SystemClock.uptimeMillis())
        schedule()
    }

    private fun schedule() {
        if (screen == null) return
        handler.removeCallbacks(tick)
        val wait = times.dueAt - SystemClock.uptimeMillis()
        if (wait > 0) handler.postDelayed(tick, wait) else send()
    }

    private fun send() {
        val screen = screen ?: return
        if (isOutdated) repaint(screen)
        val now = SystemClock.uptimeMillis()
        times.sent(now)
        if (isOutdated) times.changed(now)
        painted?.let(::pass)
        schedule()
    }

    private fun repaint(screen: VideoFrame.TextureBuffer) {
        val picture = painter.paint(screen, covers) ?: return
        painted?.release()
        painted = picture
        isOutdated = false
    }

    private fun pass(picture: VideoFrame.Buffer) {
        picture.retain()
        val frame = VideoFrame(picture, 0, System.nanoTime())
        to.onFrameCaptured(frame)
        frame.release()
    }
}

/** The capturer reuses the texture on this thread, so it can still be read once it is released. */
private fun TextureBufferImpl.lasting() = TextureBufferImpl(
    width,
    height,
    type,
    textureId,
    Matrix(transformMatrix),
    toI420Handler,
    yuvConverter,
    Runnable {}
)
