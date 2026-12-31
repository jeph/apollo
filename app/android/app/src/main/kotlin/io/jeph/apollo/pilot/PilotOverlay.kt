package io.jeph.apollo.pilot

import android.content.Context
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.WindowManager
import android.widget.FrameLayout
import io.jeph.apollo.R
import io.jeph.apollo.control.ControlBarListener
import io.jeph.apollo.control.Deed
import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.UserTouches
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
    private val bar = PilotBar(context, manager, { apollo.bubbles }, BarListener(listener))
    private val touches = UserTouches(
        context,
        manager,
        apollo = {
            (apollo.bubbles + windows.controlBounds).map { it.toScreenArea() } +
                listOfNotNull(bar.touchable)
        },
        isSheetOpen = { apollo.isSheetOpen },
        listener::onUserTouched
    )
    private var answer: CompletableDeferred<Boolean>? = null

    val ownGesture get() = touches.ownGesture
    val display get() = manager.maximumWindowMetrics.bounds.toScreenArea()

    /** Returns false if Android refuses to show it. Nobody could stop Pilot then. */
    fun open(): Boolean {
        windows.showInk(
            FrameLayout(themed).apply {
                addView(ink)
                addView(wand)
            }
        )
        touches.watch(true)
        return bar.show()
    }

    fun close() {
        touches.watch(false)
        bar.hide()
        windows.close()
    }

    override suspend fun during(touch: Deed.Touch, made: suspend () -> Miss?): Miss? {
        val isBlocked = listOf(touch.from, touch.to).any { windows.covers(it.x, it.y) }
        if (isBlocked) return Miss.BLOCKED
        return bar.during(touch.from) { apollo.during(touch.from, made) }
    }

    /** Shows that Skydive does something. */
    fun castMagic() = wand.cast()

    override fun point(at: PicturePoint) {
        ink.pointer = at
    }

    override fun show(marks: List<InkMark>) {
        ink.marks = marks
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

private class BarListener(private val listener: PilotOverlayListener) : ControlBarListener {
    override fun onStop() = listener.onStop()

    // Pilot is never paused.
    override fun onResume() = Unit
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
