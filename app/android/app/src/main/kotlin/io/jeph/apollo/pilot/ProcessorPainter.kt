package io.jeph.apollo.pilot

import org.webrtc.VideoFrame

/** Copies the picture with the processor. Works on every device. */
internal class ProcessorPainter : ScreenPainter {
    override fun paint(screen: VideoFrame.TextureBuffer): VideoFrame.Buffer? = screen.toI420()

    override fun close() = Unit
}
