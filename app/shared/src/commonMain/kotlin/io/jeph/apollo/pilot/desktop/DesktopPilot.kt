package io.jeph.apollo.pilot.desktop

import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.drawing.Recording
import io.jeph.apollo.drawing.saved
import io.jeph.apollo.pilot.Freedom
import io.jeph.apollo.pilot.InkMark
import io.jeph.apollo.pilot.InkPainter
import io.jeph.apollo.pilot.PictureClock
import io.jeph.apollo.pilot.PictureFrame
import io.jeph.apollo.pilot.PilotCanvas
import io.jeph.apollo.pilot.PilotConversation
import io.jeph.apollo.pilot.PilotListener
import io.jeph.apollo.pilot.PilotNotes
import io.jeph.apollo.pilot.PilotParts
import io.jeph.apollo.pilot.PilotTools
import io.jeph.apollo.pilot.QuestionView
import io.jeph.apollo.pilot.SkydiveCommand
import io.jeph.apollo.pilot.awaitConsent
import io.jeph.apollo.pilot.confirmTitle
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

private const val MS_PER_SECOND = 1_000.0
private val NOTES = PilotNotes(
    takenOver = "The user used the mouse or the keyboard, so what you were about to do was " +
        "dropped, what you held was let go and your ink was cleared. Don't do it again on your " +
        "own. Wait for the user.",
    wiped = "The user used the mouse or the keyboard, which cleared your ink.",
    turned = "The display changed, which cleared your ink."
)

/**
 * A session of Skydive on a computer. It only goes on while somebody calls [advance]. The [display]
 * is in logical pixels.
 */
internal class DesktopPilot(private val picture: PictureFrame, display: ScreenArea) :
    AutoCloseable {
    private val coroutines = DrivenCoroutines()
    private val now = coroutines::now
    private val clock = PictureClock()

    /** For Dart to carry out. */
    val steps = DartSteps()

    /** Of the ink. */
    val recording = Recording()
    private val painter =
        InkPainter(picture, density = 1f, recording.studio, recording.writer).apply {
            resize(display.width, display.height)
        }
    private var isInkStale = false
    private val conversation = PilotConversation(
        coroutines.scope,
        PilotParts(
            PilotComputer(picture, DartHands(steps), { this.display }, now),
            Canvas(),
            PilotTools(DartDevice(steps)) { freedom }
        ),
        NOTES,
        Listener(),
        now,
        seconds = { now() / MS_PER_SECOND }
    )
    var freedom = Freedom.USE
    var display = display
        set(value) {
            field = value
            conversation.displayTurned()
            painter.resize(value.width, value.height)
        }

    /** Returns when to call it again, or null to wait for the next event. */
    fun advance(now: Long): Long? = coroutines.advance(now)

    fun start() = conversation.start()

    fun receive(message: String) = conversation.receive(message) { clock.uptimeOf(it, now()) }

    /** WebRTC's clock has just shown [time]. */
    fun clockShowed(time: Long) {
        val _ = clock.showed(time, now())
    }

    fun userActed() = conversation.userTouched()

    fun answer(step: Long, answer: JsonElement) = steps.answer(step, answer)

    /** In the display's own pixels, of which a logical one has [pixelRatio]. */
    fun drawInk(pixelRatio: Float) {
        isInkStale = false
        recording.inkPen.saved {
            scale(pixelRatio, pixelRatio)
            painter.draw(this)
        }
    }

    override fun close() = coroutines.close()

    private inner class Canvas : PilotCanvas {
        override fun point(at: PicturePoint) = Unit

        override fun show(marks: List<InkMark>) {
            painter.marks = marks
            if (!isInkStale) steps.tell("redrawInk")
            isInkStale = true
        }

        override suspend fun confirm(confirm: SkydiveCommand.Confirm, at: PicturePoint): Boolean =
            try {
                coroutineScope {
                    val view = showQuestion(confirm.what, at)
                    val answer = async { steps.ask("awaitAnswer").jsonPrimitive.boolean }
                    val mayGoOn = awaitConsent(confirm.ms, view, answer) { text ->
                        steps.tell("sayOnQuestion") { put("text", text) }
                    }
                    answer.cancel()
                    // It would get the click that the user has just agreed to.
                    if (mayGoOn) steps.ask("removeQuestion")
                    mayGoOn
                }
            } finally {
                cancelConfirm()
            }

        private suspend fun showQuestion(what: String, at: PicturePoint): QuestionView {
            val view = steps.ask("showQuestion") {
                put("title", confirmTitle(what))
                put("isAtTop", picture.isInLowerHalf(at))
            }
            return QuestionView.entries[view.jsonPrimitive.int]
        }

        override fun cancelConfirm() = steps.tell("cancelConfirm")
    }

    private inner class Listener : PilotListener {
        override fun send(message: String) = steps.tell("send") { put("message", message) }

        override fun acted() = steps.tell("acted")

        override fun castMagic() = steps.tell("castMagic")

        override fun wrote(text: String) = steps.tell("wrote") { put("text", text) }

        override fun awaitPicture() = steps.tell("sendPicture")

        override fun passOn(message: String) = steps.tell("passOn") { put("message", message) }

        override fun hungUp() = steps.tell("hungUp")
    }
}
