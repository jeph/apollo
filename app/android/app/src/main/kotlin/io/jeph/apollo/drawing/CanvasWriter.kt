package io.jeph.apollo.drawing

import android.graphics.Paint
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import kotlin.math.ceil

internal class CanvasWriter(private val font: Typeface) : Writer {
    override fun write(text: String, size: Float, color: Int, room: Float): Words {
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = font
            textSize = size
            this.color = color
        }
        val wanted = text.lines().maxOf { ceil(paint.measureText(it)) }
        return CanvasWords(
            StaticLayout.Builder
                .obtain(text, 0, text.length, paint, minOf(wanted, room).toInt())
                .setAlignment(Layout.Alignment.ALIGN_NORMAL)
                .setIncludePad(false)
                .build()
        )
    }

    override fun forget(words: Words) = Unit
}

internal class CanvasWords(val layout: StaticLayout) : Words {
    override val width get() = layout.width.toFloat()
    override val height get() = layout.height.toFloat()
}
