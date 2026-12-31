package io.jeph.apollo.overlay

import android.content.Context
import android.content.res.Configuration
import android.graphics.PointF
import android.graphics.Rect
import android.graphics.RectF
import android.hardware.input.InputManager
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.Button
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.roundToInt

internal class DockPlace(rightEdge: Boolean, verticalPosition: Float) {
    var rightEdge = rightEdge
        private set
    var verticalPosition = verticalPosition
        private set
    val anchor by lazy { PointF() }

    /** The user dropped the bubble here. */
    fun moveTo(rightEdge: Boolean, verticalPosition: Float) {
        this.rightEdge = rightEdge
        this.verticalPosition = verticalPosition
    }
}

internal abstract class DockedBubble(context: Context) : BubbleTrail(context) {
    protected lateinit var dock: BubbleDock
    private val window = DockWindow()
    protected val busy get() = dock.busy
    val center get() = dock.center

    protected open val ignoresTouch get() = false
    protected open val hangsUp get() = false

    /** How much the docked bubble can draw on to either side, in dp from its centre. */
    protected open val reach get() = DOCK_REACH

    /** How much it can draw on above that centre. */
    protected open val headroom get() = DOCK_INSET
    val dragged get() = dock.dragging

    /** Not with animations turned off in Android's settings or while the screen is off. */
    val isAnimated get() = frames.enabled

    /** Where it can draw on the display right now. */
    val drawnArea get() = window.drawnArea

    /** Whether other apps get the touches on it. For that, Android wants it to be see-through. */
    var letsTouchesPass by window::letsTouchesPass

    /** The bubble was docked, or the user started to drag it. */
    protected open fun onPlaced() = Unit

    /** A finger came down on the bubble. */
    protected open fun onTouched() = Unit

    /** Where the bubble is on the screen right now, also while it is dragged. */
    protected val spot get() = dock.spot

    open fun show() = dock.attach()

    fun hide() = dock.hide()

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
        dock.captureAnchor()
        return super.performClick()
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (ignoresTouch) event.action = MotionEvent.ACTION_CANCEL
        return if (dock.detectTap(event)) onTap(event) else true
    }

    override fun glide(flight: Flight) = window.glide(flight)

    /** A tap that ended with [release]. */
    protected open fun onTap(release: MotionEvent) = super.performClick()

    protected inner class BubbleDock(
        private val home: () -> DockPlace,
        private val dismissAll: Boolean,
        private val dismiss: () -> Unit,
        private val avoided: () -> DockPlace? = { null }
    ) {
        private val slop = ViewConfiguration.get(context).scaledTouchSlop
        private var downX = 0f
        private var downY = 0f
        private var startX = 0f
        private var startY = 0f
        private var tracking = false
        var dragging = false
            private set
        private var moved = false

        /** The user stopped the bubble in flight. */
        private var caught = false
        private val inset get() = DOCK_INSET * density
        private val travel get() = (window.screen.height() - 2 * inset).coerceAtLeast(1f)
        private val dockY: Float
            get() {
                val place = home()
                val other = avoided()?.takeIf { it.rightEdge == place.rightEdge }
                val free = if (other == null) {
                    place.verticalPosition
                } else {
                    val spacing = 2 * inset / travel
                    clearPosition(place.verticalPosition, other.verticalPosition, spacing)
                }
                return dockY(window.screen.height(), inset, free)
            }
        val isAtRightEdge get() = home().rightEdge
        val busy get() = dragging || tracking
        val center: PointF
            get() {
                window.measureScreen()
                return PointF(window.screen.left + window.dockX, window.screen.top + dockY)
            }
        val spot get() = window.spot

        init {
            // Its window never gets key presses, but Android would still highlight it.
            isFocusable = false
            enableDismissal(if (dismissAll) "Remove all bubbles" else "Remove bubble", dismiss)
        }

        fun attach() {
            if (busy) return
            reposition()
            window.show()
        }

        fun hide() {
            stopTracking()
            window.hide()
        }

        private fun stopTracking() {
            tracking = false
            dragging = false
            reset()
        }

        fun reposition() {
            stopTracking()
            window.measureScreen()
            window.wrapBubble(spare = 0)
            window.moveTo(window.dockX, dockY)
            onPlaced()
        }

        fun captureAnchor() = home().anchor.set(spot)

        fun detectTap(event: MotionEvent): Boolean {
            if (dragging && !tracking && !window.isGrabbedBy(event)) return false
            touch.track(event)
            var tapped = false
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    onTouched()
                    downX = event.rawX
                    downY = event.rawY
                    stopFlight()
                    tracking = true
                    moved = false
                    captureAnchor()
                    touch.awaitHold(event) { if (!dragging) startDrag() }
                }

                MotionEvent.ACTION_MOVE, MotionEvent.ACTION_UP -> {
                    tapped = tracking && moveOrRelease(event)
                }

                MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_POINTER_DOWN -> {
                    tracking = false
                    if (dragging || caught) dockAt(event)
                }
            }
            return tapped
        }

        /** Holds the bubble where it is, or docks it at once if it has nearly landed. */
        private fun stopFlight() {
            val x = spot.x - window.screen.left
            val y = spot.y - window.screen.top
            caught = flying && hypot(x - window.dockX, y - dockY) >= NEAR_DOCK * density
            if (flying && !caught) reposition()
            startX = if (caught) x else window.dockX
            startY = if (caught) y else dockY
            if (!caught) return
            reset()
            dragging = false
        }

        private fun moveOrRelease(event: MotionEvent): Boolean {
            val dx = event.rawX - downX
            val dy = event.rawY - downY
            if (exceedsSlop(dx, dy, slop)) moved = true
            if (moved && !dragging) {
                startDrag()
                if (event.actionMasked == MotionEvent.ACTION_MOVE) touch.awaitHold(event) {}
            }
            if (dragging) window.drag(startX + dx, startY + dy)
            if (event.actionMasked != MotionEvent.ACTION_UP) return false
            tracking = false
            when {
                moved -> throwBubble(event, dx)
                caught -> dockAt(event)
                dragging -> reposition()
            }
            return !moved && !caught
        }

        private fun startDrag() {
            dragging = true
            window.spanScreen(startX, startY)
            val purpose = if (hangsUp) DropPurpose.HANG_UP else DropPurpose.removing(dismissAll)
            begin(window.middle, window.bottom, purpose)
            onPlaced()
        }

        private fun throwBubble(event: MotionEvent, dx: Float) {
            val release = window.release(event)
            val right = release.goesRight(window.screen.width() / density, dx / density)
            val position = (release.stopY * density - inset) / travel
            dockAt(event, DockPlace(right, position.coerceIn(0f, 1f)))
        }

        private fun dockAt(event: MotionEvent, place: DockPlace = home()) {
            dragging = true
            val release = window.release(event)
            val landed = { remove: Boolean ->
                dragging = false
                if (remove) dismiss() else show()
            }
            finish(event, place.rightEdge, landed) {
                home().moveTo(place.rightEdge, place.verticalPosition)
                val height = window.screen.height()
                release.toEdge(
                    window.dockX / density,
                    dockY / density,
                    place.rightEdge,
                    dockY(height, inset, 0f) / density..dockY(height, inset, 1f) / density
                )
            }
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
        val dockX get() = dockX(screen.width(), density, dock.isAtRightEdge)

        /** Where the bubble is in a window that wraps it. */
        private var seatX = 0f
        private var seatY = 0f
        private val below get() = maxOf(DOCK_INSET, reach) * density
        private val above get() = maxOf(below, headroom * density)

        /** Of the safe area, seen from the window. */
        val middle get() = screen.width() / 2f - params.x
        val bottom get() = (screen.height() - params.y).toFloat()
        val spot
            get() = PointF(
                screen.left + params.x + centerX * density,
                screen.top + params.y + centerY * density
            )

        val drawnArea
            get() = with(spot) {
                val side = reach * density
                RectF(x - side, y - above, x + side, y + below)
            }

        var letsTouchesPass = false
            set(value) {
                field = value
                val flag = WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
                params.flags =
                    if (value) params.flags or flag else params.flags and flag.inv()
                params.alpha = if (value) touches.maximumObscuringOpacityForTouch else 1f
                if (parent != null) windows.updateViewLayout(this@DockedBubble, params)
            }

        fun measureScreen() {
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
            seatX = seatIn(dockX, side)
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
                centerX = x - params.x / density
                centerY = y - params.y / density
            } else {
                moveTo(x * density, y * density)
            }
            invalidate()
        }

        fun release(event: MotionEvent) = touch.release(
            event,
            (spot.x - screen.left) / density,
            (spot.y - screen.top) / density
        )

        fun isGrabbedBy(event: MotionEvent) = flying &&
            event.actionMasked == MotionEvent.ACTION_DOWN &&
            hypot(event.rawX - spot.x, event.rawY - spot.y) <= DOCK_INSET * density
    }
}

/** In dp. From here on, a touch is a tap on a docked bubble. */
private const val NEAR_DOCK = 12f

/** In dp per second. A faster bubble stretches out of its own window. */
private const val MAX_WINDOW_SPEED = 300f

/** In dp. A hat swings up to 5 farther on a bubble that is that fast than on one at rest. */
private const val SWING_ROOM = 8
