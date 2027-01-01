package io.jeph.apollo.assistant.orb.pictures

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.ColorSpace
import android.graphics.HardwareRenderer
import android.graphics.PixelFormat
import android.graphics.RenderNode
import android.hardware.HardwareBuffer
import android.media.Image
import android.media.ImageReader

/** Draws with the graphics chip, as on the screen, but into a picture of [side] pixels. */
internal class PipCamera(side: Int) : AutoCloseable {
    private val reader = ImageReader.newInstance(
        side,
        side,
        PixelFormat.RGBA_8888,
        1,
        HardwareBuffer.USAGE_GPU_COLOR_OUTPUT or HardwareBuffer.USAGE_GPU_SAMPLED_IMAGE
    )
    private val node = RenderNode("picture").apply { setPosition(0, 0, side, side) }
    private val renderer = HardwareRenderer().apply {
        isOpaque = false
        setSurface(reader.surface)
        setContentRoot(node)
    }

    /** Costs much less than to [take] a picture of what it sees. */
    fun look(draw: (Canvas) -> Unit) {
        draw(node.beginRecording())
        node.endRecording()
    }

    fun take(): Bitmap {
        val status = renderer.createRenderRequest().setWaitForPresent(true).syncAndDraw()
        val image = checkNotNull(reader.acquireNextImage()) { "Nothing was drawn: $status" }
        return image.use(::copy)
    }

    private fun copy(image: Image): Bitmap {
        image.fence.use { it.awaitForever() }
        val srgb = ColorSpace.get(ColorSpace.Named.SRGB)
        return checkNotNull(image.hardwareBuffer).use { buffer ->
            checkNotNull(Bitmap.wrapHardwareBuffer(buffer, srgb))
                .copy(Bitmap.Config.ARGB_8888, false)
        }
    }

    override fun close() {
        renderer.destroy()
        reader.close()
    }
}
