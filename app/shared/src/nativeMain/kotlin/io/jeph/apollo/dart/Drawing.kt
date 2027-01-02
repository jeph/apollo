@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import io.jeph.apollo.drawing.Recording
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
