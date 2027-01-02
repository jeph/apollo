@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.pilot.PictureFrame
import io.jeph.apollo.pilot.REACTION_MS
import io.jeph.apollo.pilot.REPEAT_MS
import io.jeph.apollo.pilot.SHORTEST_GAP_MS
import io.jeph.apollo.pilot.desktop.DesktopPilot
import io.jeph.apollo.pilot.desktop.firstStep
import io.jeph.apollo.pilot.desktop.take
import kotlin.experimental.ExperimentalNativeApi
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.CPointer
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.FloatVar
import kotlinx.cinterop.UShortVar
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject

private const val NOTHING_DUE = -1L

private class Pilot(val rules: DesktopPilot) :
    Drawing,
    AutoCloseable by rules {
    override val recording get() = rules.recording
}

/**
 * How long the next picture waits after the last one, how long an unchanged one waits, and how long
 * an app has to react to what was done to it. All in milliseconds.
 */
@CName("apollo_pilot_send_times")
fun sendTimes(into: CPointer<FloatVar>, room: Int): Int = forDart(otherwise = 0) {
    floatArrayOf(SHORTEST_GAP_MS.toFloat(), REPEAT_MS.toFloat(), REACTION_MS.toFloat())
        .writeTo(into, room)
}

/** The size of Skydive's picture, and of the display in logical pixels. */
@CName("apollo_pilot_create")
fun createPilot(pictureWidth: Int, pictureHeight: Int, width: Int, height: Int): COpaquePointer? =
    createForDart {
        val display = ScreenArea(0, 0, width, height)
        Pilot(DesktopPilot(PictureFrame(pictureWidth, pictureHeight), display))
    }

/**
 * Takes an event, if there is one, and does all that is due by [now]. Returns when to call it
 * again, or -1 to wait for the next event. Both are in milliseconds.
 */
@CName("apollo_pilot_advance")
fun advancePilot(pilot: COpaquePointer, event: CPointer<UShortVar>, length: Int, now: Long): Long =
    forDart(otherwise = NOTHING_DUE) {
        val rules = pilot.kept<Pilot>().rules
        val due = rules.advance(now)
        if (length == 0) return@forDart due ?: NOTHING_DUE
        rules.take(Json.parseToJsonElement(event.readText(length)).jsonObject)
        rules.advance(now) ?: NOTHING_DUE
    }

/** What Dart has to do next. It is the same until `apollo_pilot_step_taken`. */
@CName("apollo_pilot_step")
fun pilotStep(pilot: COpaquePointer, into: CPointer<UShortVar>, room: Int): Int =
    forDart(otherwise = 0) {
        pilot.kept<Pilot>().rules.firstStep?.toString()?.writeTo(into, room) ?: 0
    }

@CName("apollo_pilot_step_taken")
fun pilotStepTaken(pilot: COpaquePointer) =
    forDart(otherwise = Unit) { pilot.kept<Pilot>().rules.steps.removeFirst() }

/** All of it, in the display's own pixels, of which a logical one has [pixelRatio]. */
@CName("apollo_pilot_draw_ink")
fun drawPilotInk(pilot: COpaquePointer, pixelRatio: Float) =
    forDart(otherwise = Unit) { pilot.kept<Pilot>().rules.drawInk(pixelRatio) }
