package io.jeph.apollo.pilot

import android.content.Context
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.WindowManager
import android.widget.FrameLayout
import io.jeph.apollo.R
import io.jeph.apollo.control.ControlOverlay
import io.jeph.apollo.control.ControlOverlayListener
import io.jeph.apollo.control.Deed
import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.toScreenArea
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeoutOrNull

private const val SECOND_MS = 1_000L
private const val CARD_LEAVES_MS = 150L

internal interface PilotOverlayListener {
    fun onStop()

    /** The user touched something else than Apollo. */
    fun onUserTouched()

    fun onTurned()
}

/** What Pilot shows over other apps. Main thread only. */
internal class PilotOverlay(
    private val context: Context,
    private val manager: WindowManager,
    private val picture: PictureFrame,
    private val apollo: ApolloWindows,
    listener: PilotOverlayListener
) : PilotCanvas,
    TouchRoom {
    private val themed = ContextThemeWrapper(context, R.style.NormalTheme)
    private val windows = PilotWindows(themed, manager)
    private val ink = InkView(themed).also {
        it.picture = picture
        it.onTurned = listener::onTurned
    }
    private val wand = WandView(themed).also { it.magic = apollo.magic }
    private val bar = ControlOverlay(
        context,
        manager,
        bubbles = { apollo.bubbles + windows.controlBounds },
        isSheetOpen = { apollo.isSheetOpen },
        BarListener(listener),
        R.string.pilot_stop_label
    )
    private var answer: CompletableDeferred<Boolean>? = null

    val ownGesture get() = bar.ownGesture
    val display get() = manager.maximumWindowMetrics.bounds.toScreenArea()

    /** Where Skydive would see Apollo instead of the app. */
    val hiding get() = listOfNotNull(bar.reach?.toScreenArea()) + apollo.drawn

    /** Returns false if Android refuses to show it. Nobody could stop Pilot then. */
    fun open(): Boolean {
        windows.showInk(
            FrameLayout(themed).apply {
                addView(ink)
                addView(wand)
            }
        )
        bar.watchTouches(true)
        bar.showStep(context.getString(R.string.pilot_on))
        return bar.reach != null
    }

    fun close() {
        bar.watchTouches(false)
        bar.hide()
        windows.close()
    }

    override suspend fun during(touch: Deed.Touch, made: suspend () -> Miss?): Miss? {
        val fingertips = listOf(touch.from, touch.to)
        val isClear = bar.clear(fingertips, mark = null) &&
            fingertips.none { windows.covers(it.x, it.y) }
        return if (isClear) apollo.during(touch.from, made) else Miss.BLOCKED
    }

    /** Shows that Skydive does something. */
    fun castMagic() = wand.cast()

    override fun point(at: PicturePoint) {
        ink.pointer = at
    }

    override fun show(marks: List<InkMark>) {
        ink.marks = marks
        marks.lastOrNull()?.let { bar.spared = ink.areaOf(it) }
    }

    override suspend fun confirm(confirm: SkydiveCommand.Confirm, at: PicturePoint): Boolean {
        val answer = CompletableDeferred<Boolean>().also { answer = it }
        val card = ConfirmCard(themed, confirm.what) { answer.complete(it) }
        val edge = if (at.y > picture.height / 2) Gravity.TOP else Gravity.BOTTOM
        if (!windows.showCard(card.view, edge, bar.clearArea)) return false
        return try {
            card.countDown(confirm.ms, answer)
        } finally {
            this.answer = null
            windows.remove(card.view)
            // Until Android has taken it away, it would get the touches meant for the app.
            delay(CARD_LEAVES_MS)
        }
    }

    override fun cancelConfirm() {
        val _ = answer?.complete(false)
    }
}

private class BarListener(private val listener: PilotOverlayListener) : ControlOverlayListener {
    override fun onStop() = listener.onStop()

    // Pilot is never paused.
    override fun onResume() = Unit

    override fun onUserTouched() = listener.onUserTouched()
}

/** Returns the answer, or true if there is none in time. */
private suspend fun ConfirmCard.countDown(ms: Long, answer: CompletableDeferred<Boolean>): Boolean {
    var left = ms
    while (left > 0) {
        count(((left + SECOND_MS - 1) / SECOND_MS).toInt())
        withTimeoutOrNull(minOf(left, SECOND_MS)) { answer.await() }?.let { return it }
        left -= SECOND_MS
    }
    return true
}
