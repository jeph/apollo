package io.jeph.apollo.pilot

import android.content.Context
import android.os.SystemClock
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import io.jeph.apollo.R
import io.jeph.apollo.control.OwnGesture
import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.TouchWatch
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
    context: Context,
    manager: WindowManager,
    private val picture: PictureFrame,
    private val isOnApollo: (x: Int, y: Int) -> Boolean,
    private val listener: PilotOverlayListener
) : PilotCanvas {
    val ownGesture = OwnGesture(SystemClock::uptimeMillis)
    private val themed = ContextThemeWrapper(context, R.style.NormalTheme)
    private val windows = PilotWindows(themed, manager)
    private val touches = TouchWatch(context, manager, ::touched)
    private val ink = InkView(themed).also {
        it.picture = picture
        it.onTurned = listener::onTurned
    }
    private val island = PilotIsland(themed, windows.islandHeight, listener::onStop)
    private var answer: CompletableDeferred<Boolean>? = null

    /** Returns false if Android refuses to show it. Nobody could stop Pilot then. */
    fun open(): Boolean {
        windows.showInk(ink)
        touches.watch(true)
        return windows.showIsland(island.view)
    }

    fun close() {
        touches.watch(false)
        windows.close()
    }

    /** Whether Skydive would touch Pilot's own controls there. */
    fun covers(x: Int, y: Int) = windows.covers(x, y)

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
        if (!windows.showCard(card.view, edge)) return false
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

    private fun touched(event: MotionEvent) {
        val x = event.rawX.toInt()
        val y = event.rawY.toInt()
        // Android gives gestures of accessibility services no tool, unlike fingers.
        val isOwn = event.getToolType(0) == MotionEvent.TOOL_TYPE_UNKNOWN &&
            ownGesture.made(event.eventTime)
        // Android only tells where a touch was if it was on another window of Apollo.
        if (!isOwn && !covers(x, y) && !isOnApollo(x, y)) listener.onUserTouched()
    }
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
