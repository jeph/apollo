@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import kotlin.experimental.ExperimentalNativeApi
import kotlin.native.concurrent.ThreadLocal
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.CPointer
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.FloatVar
import kotlinx.cinterop.StableRef
import kotlinx.cinterop.UShortVar
import kotlinx.cinterop.asStableRef
import kotlinx.cinterop.get
import kotlinx.cinterop.set

/**
 * Every function that Dart calls runs in here, because a mistake that leaves Kotlin ends the app.
 * Dart gets [otherwise] and asks `apollo_failure` what went wrong.
 */
internal inline fun <T> forDart(otherwise: T, action: () -> T): T = runCatching(action).getOrElse {
    failure = it.stackTraceToString()
    otherwise
}

/** Keeps an object for Dart until `apollo_release`. */
internal inline fun createForDart(create: () -> Any): COpaquePointer? =
    forDart(otherwise = null) { StableRef.create(create()).asCPointer() }

/** What [createForDart] kept. Dart makes sure that the type is right. */
internal inline fun <reified T : Any> COpaquePointer.kept(): T = asStableRef<T>().get()

/** Copies a text if Dart made enough room for it, and returns the room it needs. */
internal fun String.writeTo(into: CPointer<UShortVar>, room: Int): Int {
    if (length <= room) forEachIndexed { i, char -> into[i] = char.code.toUShort() }
    return length
}

/** Copies numbers if Dart made enough room for them, and returns the room they need. */
internal fun FloatArray.writeTo(into: CPointer<FloatVar>, room: Int, size: Int = this.size): Int {
    if (size <= room) for (i in 0 until size) into[i] = this[i]
    return size
}

internal fun CPointer<UShortVar>.readText(length: Int) =
    CharArray(length) { this[it].toInt().toChar() }.concatToString()

@ThreadLocal
private var failure: String? = null

@CName("apollo_failure")
fun failure(into: CPointer<UShortVar>, room: Int): Int {
    val text = failure ?: return 0
    val length = text.writeTo(into, room)
    if (length <= room) failure = null
    return length
}

@CName("apollo_has_failed")
fun hasFailed(): Boolean = failure != null

@CName("apollo_release")
fun release(kept: COpaquePointer) = forDart(otherwise = Unit) {
    val reference = kept.asStableRef<Any>()
    val value = reference.get()
    reference.dispose()
    if (value is AutoCloseable) value.close()
}
