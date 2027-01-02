package io.jeph.apollo.pilot

import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.drawing.InkPen
import io.jeph.apollo.drawing.Path
import io.jeph.apollo.drawing.Studio
import io.jeph.apollo.drawing.Words
import io.jeph.apollo.drawing.Writer
import io.jeph.apollo.drawing.saved

private const val SMALLEST_TEXT_DP = 12
private const val PADDING_DP = 8f
private const val CORNER_DP = 10f
private const val MARGIN_DP = 8f
private const val NARROWEST_SHARE = 0.5f
private const val POINTER_DP = 12f
private const val POINTER_EDGE_DP = 1f
private const val RED = 0xffff0000.toInt()
private const val BLACK = 0xff000000.toInt()
private const val WHITE = 0xffffffff.toInt()

// An arrow on a square whose edge is 1, with its tip in the corner.
private val ARROW =
    listOf(0f to 0f, 0f to 1f, .28f to .76f, .45f to 1.1f, .62f to 1f, .46f to .68f, .8f to .68f)

/** Draws what Skydive draws, where it draws it. Covers the whole display. */
class InkPainter(
    private val picture: PictureFrame,
    private val density: Float,
    private val studio: Studio,
    private val writer: Writer
) {
    private class Made<M, T>(val mark: M, val thing: T)

    private class Written(val words: Words, val left: Float, val top: Float, val colors: TextColors)

    private val arrow = studio.path {
        val size = POINTER_DP * density
        ARROW.forEachIndexed { index, (x, y) ->
            if (index == 0) moveTo(x * size, y * size) else lineTo(x * size, y * size)
        }
        close()
    }
    private var display = ScreenArea(0, 0, 0, 0)
    private var strokes = emptyList<Made<InkMark.Stroke, Path>>()
    private var texts = emptyList<Made<InkMark.Text, Words>>()
    private val scale get() = picture.scale(display)
    private val padding = PADDING_DP * density

    /** How close the text may come to the edge. */
    private val edge = MARGIN_DP * density + padding
    var marks = emptyList<InkMark>()
        set(value) {
            field = value
            make(value)
        }
    var pointer: PicturePoint? = null

    fun resize(width: Int, height: Int) {
        make(emptyList())
        display = ScreenArea(0, 0, width, height)
        make(marks)
    }

    fun draw(pen: InkPen) {
        strokes.forEach {
            val color =
                if (it.mark.isMarker) markerColor(it.mark.color) else inkColor(it.mark.color) ?: RED
            pen.line(it.thing, it.mark.width.toFloat() / scale, color)
        }
        // No platter may cover the words of another text.
        val written = texts.map { arrange(it.mark, it.thing) }
        written.forEach { pen.platter(it) }
        written.forEach {
            pen.saved {
                translate(it.left, it.top)
                words(it.words)
            }
        }
        pointer?.let { pen.point(it) }
    }

    private fun make(marks: List<InkMark>) {
        if (display.isEmpty) return
        strokes = marks.filterIsInstance<InkMark.Stroke>().sortedByDescending { it.isMarker }
            .made(strokes, studio::forget, ::line)
        texts = marks.filterIsInstance<InkMark.Text>().made(texts, writer::forget, ::write)
    }

    /** Only makes what is new, because one more line must not draw all others again. */
    private fun <M, T> List<M>.made(
        before: List<Made<M, T>>,
        forget: (T) -> Unit,
        make: (M) -> T
    ): List<Made<M, T>> {
        val now = map { mark -> before.find { it.mark === mark } ?: Made(mark, make(mark)) }
        before.filterNot(now::contains).forEach { forget(it.thing) }
        return now
    }

    private fun x(point: Double) = (point.toFloat() - picture.left(display)) / scale

    private fun y(point: Double) = (point.toFloat() - picture.top(display)) / scale

    private fun line(mark: InkMark.Stroke): Path = studio.path {
        moveTo(x(mark.points.first().x), y(mark.points.first().y))
        // A lone point still leaves a dot.
        mark.points.drop(1).ifEmpty { mark.points }.forEach { lineTo(x(it.x), y(it.y)) }
    }

    private fun write(mark: InkMark.Text): Words {
        val widest = display.width - 2 * edge
        return writer.write(
            mark.text,
            size = (mark.size.toFloat() / scale).coerceAtLeast(SMALLEST_TEXT_DP * density),
            color = textColors(mark.color, mark.ground).text,
            room = (display.width - x(mark.at.x) - edge)
                .coerceIn(widest * NARROWEST_SHARE, widest)
        )
    }

    private fun arrange(mark: InkMark.Text, words: Words) = Written(
        words,
        left = x(mark.at.x).coerceAtMost(display.width - edge - words.width).coerceAtLeast(edge),
        top = y(mark.at.y).coerceAtMost(display.height - edge - words.height).coerceAtLeast(edge),
        textColors(mark.color, mark.ground)
    )

    private fun InkPen.platter(text: Written) = roundedRectangle(
        text.left - padding,
        text.top - padding,
        text.left + text.words.width + padding,
        text.top + text.words.height + padding,
        CORNER_DP * density,
        text.colors.ground
    )

    private fun InkPen.point(at: PicturePoint) = saved {
        translate(x(at.x.toDouble()), y(at.y.toDouble()))
        shape(arrow, BLACK)
        line(arrow, POINTER_EDGE_DP * density, WHITE)
    }
}
