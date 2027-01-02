package io.jeph.apollo.overlay

import android.content.Context
import android.content.res.Configuration
import android.graphics.PointF
import android.graphics.Rect
import android.graphics.RectF
import android.hardware.input.InputManager
import android.view.MotionEvent
import android.view.WindowManager
import android.widget.Button
import androidx.core.graphics.component1
import androidx.core.graphics.component2
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.roundToInt

internal abstract class DockedBubble(context: Context) : BubbleTrail(context) {
    protected lateinit var docking: Docking
    private val dock get() = docking.dock
    private val window = DockWindow()
    protected val busy get() = dock.isBusy
    val center: PointF
        get() {
            window.measure()
            return PointF(window.screen.left + dock.dockX, window.screen.top + dock.dockY)
        }

    protected open val ignoresTouch get() = false
    protected open val hangsUp get() = false

    /** How much the docked bubble can draw on to either side, in dp from its centre. */
    protected open val reach get() = DOCK_REACH

    /** How much it can draw on above that centre. */
    protected open val headroom get() = DOCK_INSET

    /** What the docked bubble leaves free, on the display. */
    var taken = emptyList<RectF>()
        set(value) {
            if (field == value) return
            field = value
            if (parent != null) dock.makeWay()
        }
    val dragged get() = dock.isDragged

    /** Not with animations turned off in Android's settings or while the screen is off. */
    val isAnimated get() = frames.isAnimated

    /** Whether other apps get the touches on it. For that, Android wants it to be see-through. */
    var letsTouchesPass by window::letsTouchesPass

    /** The bubble was docked, or the user started to drag it. */
    protected open fun onPlaced() = Unit

    /** A finger came down on the bubble. */
    protected open fun onTouched() = Unit

    /** Where the bubble is on the screen right now, also while it is dragged. */
    protected val spot get() = window.spot

    open fun show() {
        if (busy) return
        dock.reposition()
        window.show()
    }

    fun hide() {
        dock.stop()
        window.hide()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        dock.reposition()
    }

    /** Android would otherwise go back when the bubble is flicked off the edge. */
    override fun onSizeChanged(width: Int, height: Int, oldWidth: Int, oldHeight: Int) {
        super.onSizeChanged(width, height, oldWidth, oldHeight)
        systemGestureExclusionRects = listOf(Rect(0, 0, width, height))
    }

    override fun getAccessibilityClassName(): CharSequence = Button::class.java.name

    override fun performClick(): Boolean {
        docking.onPressed()
        return super.performClick()
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (ignoresTouch) event.action = MotionEvent.ACTION_CANCEL
        return if (docking.detectTap(event)) onTap(event) else true
    }

    override fun glide(flight: Flight) = window.glide(flight)

    /** A tap that ended with [release]. */
    protected open fun onTap(release: MotionEvent) = super.performClick()

    /**
     * Keeps the bubble at its [home], beside the [avoided] bubble if that is there too. A tap may
     * open something out of it, from where it is [onPressed].
     */
    protected inner class Docking(
        home: () -> DockPlace,
        dismissAll: Boolean,
        private val dismiss: () -> Unit,
        avoided: () -> DockPlace? = { null },
        val onPressed: () -> Unit = {}
    ) : DockStage {
        val dock = BubbleDock(touch, drag, this, home, avoided)
        private val removal = DropPurpose.removing(dismissAll)
        override val width get() = window.screen.width().toFloat()
        override val height get() = window.screen.height().toFloat()
        override val taken
            get() = this@DockedBubble.taken.map {
                val (left, top) = window.screen
                StagePart(it.left - left, it.top - top, it.right - left, it.bottom - top)
            }
        override val bubbleX get() = window.spotX - window.screen.left
        override val bubbleY get() = window.spotY - window.screen.top

        init {
            touch.whenHeld(dock::held)
            // Its window never gets key presses, but Android would still highlight it.
            isFocusable = false
            enableDismissal(if (dismissAll) "Remove all bubbles" else "Remove bubble", dismiss)
        }

        fun detectTap(event: MotionEvent): Boolean {
            val phase = event.phase
            val isOurs = phase != null &&
                dock.takes(phase, event.rawX - window.spotX, event.rawY - window.spotY)
            if (!isOurs) return false
            touch.track(event)
            if (phase == TouchPhase.DOWN) onTouched()
            val isTap = dock.touch(phase, event.rawX, event.rawY, touch.speedX, touch.speedY)
            if (phase == TouchPhase.DOWN) onPressed()
            return isTap
        }

        override fun measure() = window.measure()

        override fun stop() = reset()

        override fun rest(x: Float, y: Float) {
            window.wrapBubble(spare = 0)
            window.moveTo(x, y)
            onPlaced()
        }

        override fun lift(x: Float, y: Float) {
            window.spanScreen(x, y)
            begin(window.middle, window.bottom, if (hangsUp) DropPurpose.HANG_UP else removal)
            onPlaced()
        }

        override fun drag(x: Float, y: Float) = window.drag(x, y)

        override fun fly(flight: Flight) = finish(flight, dock.isAtRightEdge) {
            dock.stop()
            show()
        }

        override fun sink(right: Boolean) = finish(flight = null, right) {
            dock.stop()
            dismiss()
        }
    }

    /** Only as big as the bubble, except while that moves fast. */
    private inner class DockWindow {
        private val windows = requireNotNull(context.getSystemService(WindowManager::class.java))
        private val touches = requireNotNull(context.getSystemService(InputManager::class.java))
        private val params = floatingWindow().apply {
            // Lets the bubble and its hat reach out of the safe area.
            flags = flags or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
        }
        private var spansScreen = false
        var screen = Rect()
            private set

        /** Where the bubble is in a window that wraps it. */
        private var seatX = 0f
        private var seatY = 0f
        private val below get() = maxOf(DOCK_INSET, reach) * density
        private val above get() = maxOf(below, headroom * density)

        /** Of the safe area, seen from the window. */
        val middle get() = screen.width() / 2f - params.x
        val bottom get() = (screen.height() - params.y).toFloat()
        val spotX get() = screen.left + params.x + centerX * density
        val spotY get() = screen.top + params.y + centerY * density
        val spot get() = PointF(spotX, spotY)

        var letsTouchesPass = false
            set(value) {
                field = value
                val flag = WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
                params.flags =
                    if (value) params.flags or flag else params.flags and flag.inv()
                params.alpha = if (value) touches.maximumObscuringOpacityForTouch else 1f
                if (parent != null) windows.updateViewLayout(this@DockedBubble, params)
            }

        fun measure() {
            screen = windows.safeArea()
        }

        fun show() {
            if (parent == null) windows.addView(this@DockedBubble, params)
        }

        fun hide() {
            if (parent != null) windows.removeViewImmediate(this@DockedBubble)
        }

        /** Leaves this many [spare] dp on every side. */
        fun wrapBubble(spare: Int) {
            spansScreen = false
            val room = spare * density
            val side = reach * density + room
            seatX = seatIn(dock.dockX, side)
            seatY = seatIn(DOCK_INSET * density, above + room)
            params.width = ceil(seatX + side).toInt()
            params.height = ceil(seatY + below + room).toInt()
            place(seatX, seatY, dock.isAtRightEdge)
        }

        /** A window starts on a whole pixel, and the bubble has to end up exactly at its [dock]. */
        private fun seatIn(dock: Float, room: Float) = dock - floor(dock - room)

        fun moveTo(x: Float, y: Float) {
            params.x = (x - seatX).roundToInt()
            params.y = (y - seatY).roundToInt()
            if (parent != null) windows.updateViewLayout(this@DockedBubble, params)
        }

        fun spanScreen(x: Float, y: Float) {
            if (spansScreen) return
            spansScreen = true
            val display = windows.currentWindowMetrics.bounds
            params.width = display.width()
            params.height = display.height()
            params.x = display.left - screen.left
            params.y = display.top - screen.top
            windows.updateViewLayout(this@DockedBubble, params)
            place(x - params.x, y - params.y, dock.isAtRightEdge)
        }

        fun drag(x: Float, y: Float) = follow(x - params.x, y - params.y)

        /** Gives the rest of the screen back to other apps as soon as the bubble is slow enough. */
        fun glide(flight: Flight) {
            val fits = if (hasFollowers) {
                !trailing && flight.distance < NEAR_DOCK
            } else {
                flight.speed < MAX_WINDOW_SPEED
            }
            // A smaller window would show as a dark box while it is still dimmed.
            if (spansScreen && fits && !dimsScreen) wrapBubble(SWING_ROOM)
            val x = flight.x.position
            val y = flight.y.position
            if (spansScreen) {
                drag.moveTo(x - params.x / density, y - params.y / density)
            } else {
                moveTo(x * density, y * density)
            }
            invalidate()
        }
    }
}

private val MotionEvent.phase
    get() = when (actionMasked) {
        MotionEvent.ACTION_DOWN -> TouchPhase.DOWN
        MotionEvent.ACTION_MOVE -> TouchPhase.MOVE
        MotionEvent.ACTION_UP -> TouchPhase.UP
        MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_POINTER_DOWN -> TouchPhase.CANCEL
        else -> null
    }

/** In dp per second. A faster bubble stretches out of its own window. */
private const val MAX_WINDOW_SPEED = 300f

/** In dp. A hat swings up to 5 farther on a bubble that is that fast than on one at rest. */
private const val SWING_ROOM = 8
