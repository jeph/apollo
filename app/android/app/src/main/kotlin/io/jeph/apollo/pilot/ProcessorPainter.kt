package io.jeph.apollo.pilot

import org.webrtc.VideoFrame

/** Lets the processor cover what Apollo shows. Works on every device. */
internal class ProcessorPainter : ScreenPainter {
    override fun paint(screen: VideoFrame.TextureBuffer, covers: List<Cover>): VideoFrame.Buffer? {
        val picture = screen.toI420() ?: return null
        val planes = VideoPicture(
            picture.width,
            picture.height,
            ColorPlane(picture.dataY, picture.strideY),
            ColorPlane(picture.dataU, picture.strideU),
            ColorPlane(picture.dataV, picture.strideV)
        )
        covers.forEach { it.strip.cover(planes) }
        return picture
    }

    override fun close() = Unit
}
