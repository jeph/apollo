package io.jeph.apollo.control

import android.os.SystemClock
import kotlin.math.roundToInt
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

private const val SIGN_FROM_END_DP = 59

/** Draws marks over everything. Main thread only. */
internal class MarkLayer(
    private val window: MarkWindow,
    private val scope: CoroutineScope,
    private val density: () -> Float,
    private val clearArea: () -> ScreenArea,
    private val areaOf: suspend (ScreenElement) -> ScreenArea?
) : ControlMarks {
    private var pointer: LiveMark? = null
    private var following: Job? = null
    private var pictures = 0
    private var owesGlow = false

    override fun announce(mark: Mark) {
        finish(isDone = false)
        if (pictures > 0) return
        val live = LiveMark(mark, signAt = (mark as? Mark.Sign)?.place())
        pointer = live
        window.add(live)
        if (mark is Mark.Outline) following = scope.launch { follow(live, mark.element.element) }
    }

    override suspend fun awaitAnnounced() {
        val live = pointer ?: return
        val _ = withTimeoutOrNull(FRAME_TAKES_MS) { live.drawn.await() }
        delay(live.progress.leadLeft(now()))
    }

    override fun correct(mark: Mark) {
        pointer?.correct(mark, now())
    }

    override fun begin() {
        val live = pointer ?: return
        live.progress.begin(now())
        if ((live.mark as? Mark.Outline)?.opensKeyboard == true) finish(isDone = false)
    }

    override fun finish(isDone: Boolean) {
        following?.cancel()
        following = null
        pointer?.progress?.finish(now(), isDone)
        pointer = null
    }

    override fun glow() {
        if (pictures > 0) {
            owesGlow = true
        } else if (!window.isGlowing) {
            window.add(Glow())
        }
    }

    override suspend fun <T> withoutMarks(take: suspend () -> T): T {
        pictures++
        return try {
            finish(isDone = false)
            window.wipe()
            take()
        } finally {
            pictures--
            if (pictures == 0 && owesGlow) {
                owesGlow = false
                glow()
            }
        }
    }

    private suspend fun follow(live: LiveMark, element: ScreenElement) {
        var last = element.area
        while (true) {
            delay(MarkTiming.FOLLOW_MS)
            val area = areaOf(element) ?: return live.progress.finish(now(), isDone = false)
            if (area != last) live.move(area, now())
            last = area
        }
    }

    private fun Mark.Sign.place() =
        signPlace(direction, area, clearArea(), (SIGN_FROM_END_DP * density()).roundToInt())

    private fun now() = SystemClock.uptimeMillis()
}
