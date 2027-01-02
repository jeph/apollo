@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import io.jeph.apollo.assistant.CardRoom
import io.jeph.apollo.assistant.OpenSide
import io.jeph.apollo.assistant.SideContent
import io.jeph.apollo.assistant.TOUCH_PAUSE_MS
import io.jeph.apollo.live.LIVE_ON
import kotlin.experimental.ExperimentalNativeApi
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.CPointer
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.FloatVar
import kotlinx.cinterop.UShortVar

private fun COpaquePointer.openSide() = kept<OpenSide>()

@CName("apollo_open_side_create")
fun createOpenSide(): COpaquePointer? = createForDart(::OpenSide)

@CName("apollo_open_side_toggle_buttons")
fun toggleButtons(side: COpaquePointer) =
    forDart(otherwise = Unit) { side.openSide().toggleButtons() }

@CName("apollo_open_side_close")
fun closeSide(side: COpaquePointer) = forDart(otherwise = Unit) { side.openSide().close() }

/** An empty [question] is none. Returns the place of the [SideContent], or -1 for none. */
@CName("apollo_open_side_follow")
fun followQuestion(side: COpaquePointer, question: CPointer<UShortVar>, length: Int): Int =
    forDart(otherwise = -1) {
        val id = question.readText(length).ifEmpty { null }
        side.openSide().follow(id)?.ordinal ?: -1
    }

/** What says outside the app that a call is on. */
@CName("apollo_live_on")
fun liveOn(into: CPointer<UShortVar>, room: Int): Int =
    forDart(otherwise = 0) { LIVE_ON.writeTo(into, room) }

@CName("apollo_touch_pause_ms")
fun touchPause(): Int = TOUCH_PAUSE_MS.toInt()

/**
 * The biggest card beside a bubble whose middle is [bubble] below the top of the area. Writes its
 * left, top, width and height.
 */
@CName("apollo_card_room")
fun cardRoom(
    areaWidth: Int,
    areaHeight: Int,
    bubble: Int,
    onRight: Boolean,
    into: CPointer<FloatVar>,
    room: Int
): Int = forDart(otherwise = 0) {
    val card = CardRoom(areaWidth, areaHeight, density = 1f)
    val top = card.top(bubble - card.maxHeight / 2, card.maxHeight)
    listOf(card.left(onRight), top, card.width, card.maxHeight)
        .map(Int::toFloat).toFloatArray().writeTo(into, room)
}
