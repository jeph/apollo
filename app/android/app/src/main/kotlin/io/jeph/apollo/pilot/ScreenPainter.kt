package io.jeph.apollo.pilot

import android.util.Log
import org.webrtc.VideoFrame

private const val TAG = "ScreenPainter"

/**
 * Copies pictures of the screen for Skydive, because Android draws the next one over them. Only for
 * the capturer's thread.
 */
internal interface ScreenPainter {
    /** Returns null while Skydive's pictures from before are still in use. */
    fun paint(screen: VideoFrame.TextureBuffer): VideoFrame.Buffer?

    fun close()
}

/** Prefers the [first] one until it fails, as graphics chips differ. */
internal class FallbackPainter(
    private val first: ScreenPainter,
    private val second: ScreenPainter,
    private val warn: (Throwable) -> Unit = { Log.w(TAG, "The graphics chip can't do it", it) }
) : ScreenPainter {
    private var current = first

    override fun paint(screen: VideoFrame.TextureBuffer): VideoFrame.Buffer? {
        if (current === second) return second.paint(screen)
        return runCatching { first.paint(screen) }.getOrElse { problem ->
            warn(problem)
            current = second
            second.paint(screen)
        }
    }

    override fun close() {
        first.close()
        second.close()
    }
}
