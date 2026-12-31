package io.jeph.apollo.pilot

import android.os.Handler
import org.webrtc.CapturerObserver
import org.webrtc.VideoFrame

private const val SHORTEST_GAP_NS = 60_000_000L
private const val REPEAT_MS = 200L

/**
 * Android only sends a picture when the screen changes, but Skydive waits for the next one before
 * it goes on. This repeats the latest picture while nothing changes. Runs on the thread of
 * [handler], which has to be the capturer's.
 */
internal class ScreenFrames(private val to: CapturerObserver, private val handler: Handler) :
    CapturerObserver {
    private var latest: VideoFrame.I420Buffer? = null
    private var sentAt = 0L
    private var isUnsent = false
    private val tick = object : Runnable {
        override fun run() {
            send()
            handler.postDelayed(this, REPEAT_MS)
        }
    }

    override fun onCapturerStarted(success: Boolean) {
        to.onCapturerStarted(success)
        if (success) handler.postDelayed(tick, REPEAT_MS)
    }

    override fun onCapturerStopped() {
        handler.removeCallbacks(tick)
        latest?.release()
        latest = null
        to.onCapturerStopped()
    }

    override fun onFrameCaptured(frame: VideoFrame) {
        val picture = frame.buffer.toI420() ?: return
        latest?.release()
        latest = picture
        val gap = System.nanoTime() - sentAt
        if (gap >= SHORTEST_GAP_NS) {
            send()
        } else if (!isUnsent) {
            isUnsent = true
            handler.postDelayed(::sendUnsent, (SHORTEST_GAP_NS - gap) / NS_PER_MS + 1)
        }
    }

    private fun sendUnsent() {
        if (isUnsent) send()
    }

    private fun send() {
        val picture = latest ?: return
        isUnsent = false
        sentAt = System.nanoTime()
        picture.retain()
        val frame = VideoFrame(picture, 0, sentAt)
        to.onFrameCaptured(frame)
        frame.release()
    }

    private companion object {
        const val NS_PER_MS = 1_000_000L
    }
}
