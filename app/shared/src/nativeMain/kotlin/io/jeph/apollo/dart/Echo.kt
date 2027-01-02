@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import io.jeph.apollo.drawing.Recording
import io.jeph.apollo.drawing.Words
import io.jeph.apollo.drawing.saved
import kotlin.experimental.ExperimentalNativeApi
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.CPointer
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.FloatVar
import kotlinx.cinterop.UShortVar

/** Lets Dart's tests try every way of talking to Kotlin, because Pip doesn't do all of them. */
private class Echo(val text: String) : Drawing {
    override val recording = Recording()
    private val glow = recording.studio.radial(RADIUS, from = RED, to = RED)

    init {
        recording.studio.program("pip")
        recording.studio.program(text)
    }

    fun numbers(value: Float): FloatArray {
        require(value.isFinite()) { "“$text” can't echo $value" }
        return FloatArray(text.length) { value * it }
    }

    var words: Words? = null

    /** A disc for each character, next to each other. */
    fun draw() = text.indices.forEach {
        recording.pen.saved {
            translate(RADIUS * (2 * it + 1), RADIUS)
            circle(RADIUS, glow)
        }
    }

    /** As large as Dart said that the text is. */
    fun drawWords() {
        words?.let { recording.pen.rectangle(0f, 0f, it.width, it.height, RED) }
    }
}

@CName("apollo_echo_create")
fun createEcho(text: CPointer<UShortVar>, length: Int): COpaquePointer? =
    createForDart { Echo(text.readText(length)) }

@CName("apollo_echo_text")
fun echoText(echo: COpaquePointer, into: CPointer<UShortVar>, room: Int): Int =
    forDart(otherwise = 0) { echo.kept<Echo>().text.writeTo(into, room) }

@CName("apollo_echo_numbers")
fun echoNumbers(echo: COpaquePointer, value: Float, into: CPointer<FloatVar>, room: Int): Int =
    forDart(otherwise = 0) { echo.kept<Echo>().numbers(value).writeTo(into, room) }

@CName("apollo_echo_write")
fun writeEcho(echo: COpaquePointer, room: Float) = forDart(otherwise = Unit) {
    echo.kept<Echo>().run { words = recording.writer.write(text, 2 * RADIUS, RED, room) }
}

@CName("apollo_echo_draw")
fun drawEcho(echo: COpaquePointer) = forDart(otherwise = Unit) {
    echo.kept<Echo>().run {
        draw()
        drawWords()
    }
}

private const val RED = 0xFFFF0000.toInt()
private const val RADIUS = 5f
