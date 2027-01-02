@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import io.jeph.apollo.drawing.Recording
import io.jeph.apollo.drawing.lowerHalf
import io.jeph.apollo.drawing.upperHalf
import kotlin.experimental.ExperimentalNativeApi
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.CPointer
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.FloatVar
import kotlinx.cinterop.UShortVar

/** Something that Dart keeps and that draws for it. */
internal interface Drawing {
    val recording: Recording
}

/** Hands over all steps since the last time, which Dart plays once. */
@CName("apollo_frame")
fun frame(drawing: COpaquePointer, into: CPointer<FloatVar>, room: Int): Int =
    forDart(otherwise = 0) {
        drawing.kept<Drawing>().recording.run {
            steps.writeTo(into, room, size).also { if (it <= room) startAgain() }
        }
    }

/** The name of a shader in the steps, or nothing if there are fewer shaders. */
@CName("apollo_shader_name")
fun shaderName(drawing: COpaquePointer, number: Int, into: CPointer<UShortVar>, room: Int): Int =
    forDart(otherwise = 0) {
        drawing.kept<Drawing>().recording.programs.getOrNull(number)?.writeTo(into, room) ?: 0
    }

/**
 * What Dart has to measure before the next frame: the number of the text, the size of its font, its
 * color and how wide it may get. Nothing if there is no more.
 */
@CName("apollo_words_look")
fun wordsLook(drawing: COpaquePointer, into: CPointer<FloatVar>, room: Int): Int =
    forDart(otherwise = 0) {
        drawing.nextWords()?.run {
            floatArrayOf(number, fontSize, color.upperHalf, color.lowerHalf, this.room)
                .writeTo(into, room)
        } ?: 0
    }

@CName("apollo_words_text")
fun wordsText(drawing: COpaquePointer, into: CPointer<UShortVar>, room: Int): Int =
    forDart(otherwise = 0) { drawing.nextWords()?.text?.writeTo(into, room) ?: 0 }

@CName("apollo_words_measured")
fun wordsMeasured(drawing: COpaquePointer, width: Float, height: Float) =
    forDart(otherwise = Unit) { drawing.kept<Drawing>().recording.words.measured(width, height) }

private fun COpaquePointer.nextWords() = kept<Drawing>().recording.words.next
