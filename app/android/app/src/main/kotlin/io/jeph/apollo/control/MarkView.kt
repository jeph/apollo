package io.jeph.apollo.control

import android.animation.ValueAnimator
import android.content.Context
import android.content.res.Configuration
import android.graphics.Canvas
import android.os.SystemClock
import android.view.View
import kotlinx.coroutines.CompletableDeferred

/** Something that is on the screen for a moment. */
internal sealed interface Drawing {
    val isShown: Boolean

    fun shown(now: Long)

    fun isOver(now: Long): Boolean
}

internal class LiveMark(mark: Mark, val signAt: ScreenPoint? = null) : Drawing {
    private val area = (mark as? Mark.Outline)?.let { GlidingArea(it.area) }
    val progress = MarkProgress(if (mark is Mark.Sign) MarkTiming.SCROLL_MS else 0)

    /** Completes once the user can see this. */
    val drawn = CompletableDeferred<Unit>()
    var mark = mark
        private set
    var tracks = mark.tracks
        private set
    override val isShown get() = drawn.isCompleted

    fun correct(to: Mark, now: Long) {
        if (to is Mark.Outline) move(to.area, now)
        mark = to
        tracks = to.tracks
    }

    fun move(to: ScreenArea, now: Long) {
        area?.move(to, now)
    }

    fun box(now: Long): Box? = area?.at(now)

    override fun shown(now: Long) {
        progress.shown(now)
        val _ = drawn.complete(Unit)
    }

    override fun isOver(now: Long) = progress.isOver(now)
}

internal class Glow : Drawing {
    private var shownAt: Long? = null
    override val isShown get() = shownAt != null

    override fun shown(now: Long) {
        shownAt = shownAt ?: now
    }

    fun share(now: Long) = share(now, shownAt, MarkTiming.GLOW_MS)

    override fun isOver(now: Long) = share(now) >= 1f
}

/** Covers the whole display. */
internal class MarkView(context: Context) : View(context) {
    private val drawings = mutableListOf<Drawing>()
    private val place = IntArray(2)
    private val moment = Moment()
    private lateinit var painter: MarkPainter

    /** Called when there is nothing left to draw. */
    var onEmpty: () -> Unit = {}

    val isGlowing get() = drawings.any { it is Glow }

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
    }

    fun add(drawing: Drawing) {
        drawings += drawing
        invalidate()
    }

    fun wipe() {
        drawings.clear()
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        val now = SystemClock.uptimeMillis()
        val _ = drawings.removeAll { it.isOver(now) }
        if (drawings.isEmpty()) {
            val _ = post { if (drawings.isEmpty()) onEmpty() }
            return
        }
        moment.ms = now
        moment.isMoving = ValueAnimator.areAnimatorsEnabled()
        getLocationOnScreen(place)
        canvas.translate(-place[0].toFloat(), -place[1].toFloat())
        for (drawing in drawings) {
            drawing.shown(now)
            painter.draw(canvas, drawing, moment)
        }
        postInvalidateOnAnimation()
    }

    /** What has been drawn is where things were before the display turned or changed its size. */
    override fun onSizeChanged(width: Int, height: Int, oldWidth: Int, oldHeight: Int) {
        val _ = drawings.removeAll { it.isShown }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        painter = MarkPainter(this)
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        // The theme or font size may have changed since it was needed last.
        painter = MarkPainter(this)
    }

    /** Otherwise the last frame would be the first thing on the lock screen. */
    override fun onScreenStateChanged(screenState: Int) {
        if (screenState == SCREEN_STATE_OFF) onEmpty()
    }
}
