package io.jeph.apollo.pilot

import android.graphics.Matrix
import android.opengl.GLES20
import android.os.Handler
import org.webrtc.GlRectDrawer
import org.webrtc.GlTextureFrameBuffer
import org.webrtc.GlUtil
import org.webrtc.TextureBufferImpl
import org.webrtc.VideoFrame
import org.webrtc.VideoFrameDrawer

/** One is shown while the encoder reads another and the next is painted. */
private const val PAGES = 3

/** Copies the picture with nothing but OpenGL ES 2, which every device has. Uses the GL context it runs in. */
internal class GraphicsPainter(private val handler: Handler) : ScreenPainter {
    private class Page {
        val paper = GlTextureFrameBuffer(GLES20.GL_RGBA)
        var isFree = true
    }

    private val pages = lazy { List(PAGES) { Page() } }

    private val brush = lazy { GlRectDrawer() }

    override fun paint(screen: VideoFrame.TextureBuffer): VideoFrame.Buffer? {
        val page = pages.value.firstOrNull { it.isFree } ?: return null
        page.paper.setSize(screen.width, screen.height)
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, page.paper.frameBufferId)
        screen.draw()
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
        // The encoder reads it from another thread.
        GLES20.glFinish()
        GlUtil.checkNoGLES2Error("ScreenPainter")
        page.isFree = false
        return screen.sameAs(page.paper.textureId) { handler.post { page.isFree = true } }
    }

    private fun VideoFrame.TextureBuffer.draw() = VideoFrameDrawer.drawTexture(
        brush.value,
        this,
        Matrix(),
        width,
        height,
        0,
        0,
        width,
        height
    )

    private fun VideoFrame.TextureBuffer.sameAs(
        texture: Int,
        onUnused: () -> Unit
    ): TextureBufferImpl {
        val from = this as TextureBufferImpl
        return TextureBufferImpl(
            width,
            height,
            VideoFrame.TextureBuffer.Type.RGB,
            texture,
            Matrix(),
            from.toI420Handler,
            from.yuvConverter,
            Runnable(onUnused)
        )
    }

    override fun close() {
        if (brush.isInitialized()) brush.value.release()
        if (pages.isInitialized()) pages.value.forEach { it.paper.release() }
    }
}
