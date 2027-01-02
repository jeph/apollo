@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import kotlin.experimental.ExperimentalNativeApi
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.CPointer
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.FloatVar
import kotlinx.cinterop.UShortVar

/** Lets Dart's tests try every way of talking to Kotlin, because Pip doesn't do all of them. */
private class Echo(val text: String) {
    fun numbers(value: Float): FloatArray {
        require(value.isFinite()) { "“$text” can't echo $value" }
        return FloatArray(text.length) { value * it }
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
