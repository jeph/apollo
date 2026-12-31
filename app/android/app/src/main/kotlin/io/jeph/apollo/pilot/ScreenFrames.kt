package io.jeph.apollo.pilot

import android.os.Handler
import org.webrtc.CapturerObserver
import org.webrtc.JavaI420Buffer
import org.webrtc.VideoFrame
import org.webrtc.YuvHelper

private const val SHORTEST_GAP_NS = 60_000_000L
private const val REPEAT_MS = 200L

/**
 * Android only sends a picture when the screen changes, but Skydive waits for the next one before
 * it goes on. This repeats the latest picture while nothing changes. Runs on the thread of
 * [handler], which has to be the capturer's.
 */
internal class ScreenFrames(
    private val to: CapturerObserver,
    private val handler: Handler,
    private val onChange: () -> Unit
) : CapturerObserver {
    /** Goes over every picture. */
    @Volatile var strip: Strip? = null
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
        onChange()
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
        val frame = VideoFrame(picture.under(strip), 0, sentAt)
        to.onFrameCaptured(frame)
        frame.release()
    }

    private companion object {
        const val NS_PER_MS = 1_000_000L
    }
}

/** A copy, as the picture has to stay whole for when the [strip] is somewhere else. */
private fun VideoFrame.I420Buffer.under(strip: Strip?): VideoFrame.I420Buffer {
    if (strip == null) return also { it.retain() }
    val copy = JavaI420Buffer.allocate(width, height)
    YuvHelper.I420Copy(
        dataY,
        strideY,
        dataU,
        strideU,
        dataV,
        strideV,
        copy.dataY,
        copy.strideY,
        copy.dataU,
        copy.strideU,
        copy.dataV,
        copy.strideV,
        width,
        height
    )
    strip.cover(copy.planes())
    return copy
}

private fun VideoFrame.I420Buffer.planes() = VideoPicture(
    width,
    height,
    ColorPlane(dataY, strideY),
    ColorPlane(dataU, strideU),
    ColorPlane(dataV, strideV)
)
