package io.jeph.apollo.pilot

import android.content.Context
import android.graphics.Canvas
import android.view.View
import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.drawing.CanvasInkPen
import io.jeph.apollo.drawing.CanvasStudio
import io.jeph.apollo.drawing.CanvasWriter
import io.jeph.apollo.overlay.appFont

/** Shows what Skydive draws. Covers the whole display. */
internal class InkView(context: Context) : View(context) {
    lateinit var picture: PictureFrame
    var onTurned = {}
    private val pen = CanvasInkPen()
    private val painter by lazy {
        InkPainter(
            picture,
            resources.displayMetrics.density,
            CanvasStudio { error("Ink has no shader") },
            CanvasWriter(context.appFont("SemiBold"))
        )
    }

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
    }

    fun show(marks: List<InkMark>) {
        painter.marks = marks
        invalidate()
    }

    fun point(at: PicturePoint) {
        painter.pointer = at
        invalidate()
    }

    override fun onSizeChanged(width: Int, height: Int, oldWidth: Int, oldHeight: Int) {
        super.onSizeChanged(width, height, oldWidth, oldHeight)
        painter.resize(width, height)
        if (oldWidth == 0) return
        painter.pointer = null
        onTurned()
    }

    override fun onDraw(canvas: Canvas) = painter.draw(pen.on(canvas))
}
