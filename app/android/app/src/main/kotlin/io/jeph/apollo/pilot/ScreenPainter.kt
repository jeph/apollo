package io.jeph.apollo.pilot

import android.util.Log
import org.webrtc.VideoFrame

private const val TAG = "ScreenPainter"

/** Turns pictures of the screen into pictures for Skydive. Only for the capturer's thread. */
internal interface ScreenPainter {
    /** Returns null while Skydive's pictures from before are still in use. */
    fun paint(screen: VideoFrame.TextureBuffer, covers: List<Cover>): VideoFrame.Buffer?

    fun close()
}

/** Prefers the [first] one until it fails, as graphics chips differ. */
internal class FallbackPainter(
    private val first: ScreenPainter,
    private val second: ScreenPainter,
    private val warn: (Throwable) -> Unit = { Log.w(TAG, "The graphics chip can't do it", it) }
) : ScreenPainter {
    private var current = first

    override fun paint(screen: VideoFrame.TextureBuffer, covers: List<Cover>): VideoFrame.Buffer? {
        if (current === second) return second.paint(screen, covers)
        return runCatching { first.paint(screen, covers) }.getOrElse { problem ->
            warn(problem)
            current = second
            second.paint(screen, covers)
        }
    }

    override fun close() {
        first.close()
        second.close()
    }
}
