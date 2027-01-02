package io.jeph.apollo.assistant.orb

import android.content.res.Resources
import android.graphics.HardwareRenderer
import android.graphics.PixelFormat
import android.graphics.RenderNode
import android.hardware.HardwareBuffer
import android.media.ImageReader
import android.os.Handler
import android.os.Looper
import io.jeph.apollo.assistant.orb.pip.PipFigure
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.assistant.orb.pip.pipStudio
import io.jeph.apollo.drawing.CanvasPen

/**
 * Draws Pip in a [hat] once where nobody sees it. Android compiles its shaders for that, which can take
 * half a second, and has them ready from then on.
 */
internal fun Resources.drawPipUnseen(hat: PipHat?) {
    val reader = ImageReader.newInstance(
        SIDE,
        SIDE,
        PixelFormat.RGBA_8888,
        1,
        HardwareBuffer.USAGE_GPU_COLOR_OUTPUT or HardwareBuffer.USAGE_GPU_SAMPLED_IMAGE
    )
    val picture = RenderNode("unseen").apply { setPosition(0, 0, SIDE, SIDE) }
    val middle = SIDE / 2f
    PipFigure(pipStudio(this), hat).apply {
        jumpToMood()
        draw(CanvasPen().on(picture.beginRecording()), OrbPlace(middle, middle, DIAMETER))
        picture.endRecording()
    }
    val renderer = HardwareRenderer().apply {
        setSurface(reader.surface)
        setContentRoot(picture)
    }
    // Waiting for the picture here would block the main thread.
    reader.setOnImageAvailableListener({
        renderer.destroy()
        it.close()
    }, Handler(Looper.getMainLooper()))
    val _ = renderer.createRenderRequest().syncAndDraw()
}

private const val SIDE = 64
private const val DIAMETER = 24f
