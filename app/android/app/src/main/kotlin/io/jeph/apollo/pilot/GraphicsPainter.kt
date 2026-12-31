package io.jeph.apollo.pilot

import android.graphics.Matrix
import android.opengl.GLES20
import android.opengl.GLUtils
import android.os.Handler
import org.webrtc.GlRectDrawer
import org.webrtc.GlTextureFrameBuffer
import org.webrtc.GlUtil
import org.webrtc.RendererCommon
import org.webrtc.TextureBufferImpl
import org.webrtc.VideoFrame
import org.webrtc.VideoFrameDrawer

/** One is shown while the encoder reads another and the next is painted. */
private const val PAGES = 3
private const val MIDDLE = 0.5f

/** Paints with nothing but OpenGL ES 2, which every device has. Uses the GL context it runs in. */
internal class GraphicsPainter(private val handler: Handler) : ScreenPainter {
    private class Page {
        val paper = GlTextureFrameBuffer(GLES20.GL_RGBA)
        var isFree = true
    }

    private val pages = lazy { List(PAGES) { Page() } }

    /** A drawer only keeps one shader, and these need different ones. */
    private val screenBrush = lazy { GlRectDrawer() }
    private val coverBrush = lazy { GlRectDrawer() }
    private val textures = CoverTextures()

    override fun paint(screen: VideoFrame.TextureBuffer, covers: List<Cover>): VideoFrame.Buffer? {
        val page = pages.value.firstOrNull { it.isFree } ?: return null
        page.paper.setSize(screen.width, screen.height)
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, page.paper.frameBufferId)
        screen.draw()
        textures.of(covers).forEach { (cover, texture) -> cover.draw(texture, screen.height) }
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
        // The encoder reads it from another thread.
        GLES20.glFinish()
        GlUtil.checkNoGLES2Error("ScreenPainter")
        page.isFree = false
        return screen.sameAs(page.paper.textureId) { handler.post { page.isFree = true } }
    }

    private fun VideoFrame.TextureBuffer.draw() = VideoFrameDrawer.drawTexture(
        screenBrush.value,
        this,
        Matrix(),
        width,
        height,
        0,
        0,
        width,
        height
    )

    /** OpenGL counts from the bottom, and Android's bitmaps start at the top. */
    private fun Cover.draw(texture: Int, height: Int) = coverBrush.value.drawRgb(
        texture,
        UPSIDE_DOWN,
        area.width,
        area.height,
        area.left,
        height - area.bottom,
        area.width,
        area.height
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
        textures.clear()
        listOf(screenBrush, coverBrush).filter { it.isInitialized() }.forEach { it.value.release() }
        if (pages.isInitialized()) pages.value.forEach { it.paper.release() }
    }

    private companion object {
        val UPSIDE_DOWN: FloatArray = RendererCommon.convertMatrixFromAndroidGraphicsMatrix(
            Matrix().apply { setScale(1f, -1f, 0f, MIDDLE) }
        )
    }
}

/** Keeps the covers in graphics memory until there are others. */
private class CoverTextures {
    private var shown = emptyMap<Cover, Int>()

    fun of(covers: List<Cover>): Map<Cover, Int> {
        if (covers != shown.keys.toList()) {
            clear()
            shown = covers.associateWith(::upload)
        }
        return shown
    }

    fun clear() {
        val textures = shown.values.toIntArray()
        if (textures.isNotEmpty()) GLES20.glDeleteTextures(textures.size, textures, 0)
        shown = emptyMap()
    }

    private fun upload(cover: Cover): Int {
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        val texture = GlUtil.generateTexture(GLES20.GL_TEXTURE_2D)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texture)
        GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, cover.bitmap, 0)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, 0)
        return texture
    }
}
