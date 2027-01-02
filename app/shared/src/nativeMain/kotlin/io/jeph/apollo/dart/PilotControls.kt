@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.control.besides
import io.jeph.apollo.pilot.BarSpot
import io.jeph.apollo.pilot.CONFIRM_AGREE
import io.jeph.apollo.pilot.CONFIRM_DECLINE
import io.jeph.apollo.pilot.PILOT_ON
import io.jeph.apollo.pilot.STOP_PILOT
import kotlin.experimental.ExperimentalNativeApi
import kotlinx.cinterop.CPointer
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.FloatVar
import kotlinx.cinterop.IntVar
import kotlinx.cinterop.UShortVar
import kotlinx.cinterop.get
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

private const val AREA_NUMBERS = 4
private val WORDING = buildJsonObject {
    put("isOn", PILOT_ON)
    put("stop", STOP_PILOT)
    put("decline", CONFIRM_DECLINE)
    put("agree", CONFIRM_AGREE)
}.toString()

/** What the banner and the buttons of a question say. */
@CName("apollo_pilot_wording")
fun pilotWording(into: CPointer<UShortVar>, room: Int): Int =
    forDart(otherwise = 0) { WORDING.writeTo(into, room) }

/** Writes where a bar is, as shares of the room around it. */
@CName("apollo_bar_spot")
fun barSpot(
    bar: CPointer<IntVar>,
    area: CPointer<IntVar>,
    into: CPointer<FloatVar>,
    room: Int
): Int = forDart(otherwise = 0) {
    val spot = BarSpot.of(bar.readArea(), area.readArea())
    floatArrayOf(spot.across, spot.down).writeTo(into, room)
}

/** Writes the left and top of a bar, which only has to have the right size in [bar]. */
@CName("apollo_bar_place")
fun barPlace(
    across: Float,
    down: Float,
    bar: CPointer<IntVar>,
    area: CPointer<IntVar>,
    into: CPointer<FloatVar>,
    room: Int
): Int = forDart(otherwise = 0) {
    val place = BarSpot(across, down).place(bar.readArea(), area.readArea())
    floatArrayOf(place.left.toFloat(), place.top.toFloat()).writeTo(into, room)
}

/** Writes the top and bottom of the area above or below the bar, where a question can be. */
@CName("apollo_room_beside_bar")
fun roomBesideBar(
    bar: CPointer<IntVar>,
    area: CPointer<IntVar>,
    into: CPointer<FloatVar>,
    room: Int
): Int = forDart(otherwise = 0) {
    val free = area.readArea().besides(bar.readArea())
    floatArrayOf(free.top.toFloat(), free.bottom.toFloat()).writeTo(into, room)
}

/** Dart writes the left, top, right and bottom. */
private fun CPointer<IntVar>.readArea(): ScreenArea {
    val (left, top, right, bottom) = IntArray(AREA_NUMBERS) { this[it] }
    return ScreenArea(left, top, right, bottom)
}
