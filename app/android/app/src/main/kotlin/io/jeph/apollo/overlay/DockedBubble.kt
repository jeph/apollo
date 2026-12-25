package io.jeph.apollo.overlay

import android.content.Context
import android.content.res.Configuration
import android.graphics.PointF
import android.graphics.Rect
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.Button
import kotlin.math.roundToInt

internal open class DockPlace(rightEdge: Boolean, verticalPosition: Float) {
    var rightEdge = rightEdge
        private set
    var verticalPosition = verticalPosition
        private set
    val anchor by lazy { PointF() }

    /** The user dropped the bubble here. */
    open fun moveTo(rightEdge: Boolean, verticalPosition: Float) {
        this.rightEdge = rightEdge
        this.verticalPosition = verticalPosition
    }
}

internal abstract class DockedBubble(context: Context) : BubbleTrail(context) {
    protected lateinit var dock: BubbleDock
    protected val busy get() = dock.busy
    val center get() = dock.center

    protected open val ignoresTouch get() = false
    protected open val hangsUp get() = false

    /** How much of the screen beside the docked bubble it can draw on, in dp from its centre. */
    protected open val reach get() = DOCK_REACH
    val dragged get() = dock.dragging

    /** The bubble was docked, or the user started to drag it. */
    protected open fun onPlaced() = Unit

    /** Where the bubble is on the screen right now, also while it is dragged. */
    protected val spot get() = dock.spot

    open fun show() = dock.attach()

    fun hide() = dock.hide()

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        dock.reposition()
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

    /** A tap that ended with [release]. */
    protected open fun onTap(release: MotionEvent) = super.performClick()

    protected inner class BubbleDock(
        private val home: () -> DockPlace,
        private val dismissAll: Boolean,
        private val dismiss: () -> Unit,
        private val avoided: () -> DockPlace? = { null }
    ) {
        private val windows = requireNotNull(context.getSystemService(WindowManager::class.java))
        private val window = floatingWindow().apply {
            // Keeps the bubble in place when only its glow reaches out of the safe area.
            flags = flags or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
        }
        private val slop = ViewConfiguration.get(context).scaledTouchSlop
        private var screen = Rect()
        private val screenWidth get() = screen.width()
        private val screenHeight get() = screen.height()
        private val rightEdge get() = home().rightEdge
        private val verticalPosition get() = home().verticalPosition
        private var downX = 0f
        private var downY = 0f
        private var startX = 0f
        private var startY = 0f
        private var tracking = false
        var dragging = false
            private set
        private var moved = false
        private val inset get() = DOCK_INSET * density
        private val dockX get() = dockX(screenWidth, density, rightEdge)
        private val dockY get() = dockY(rightEdge, verticalPosition)
        private val travel get() = (screenHeight - 2 * inset).coerceAtLeast(1f)
        val busy get() = dragging || tracking
        val center: PointF
            get() {
                screen = windows.safeArea()
                return PointF(screen.left + dockX, screen.top + dockY)
            }
        val spot
            get() = PointF(
                screen.left + window.x + centerX * density,
                screen.top + window.y + centerY * density
            )

        init {
            // Its window never gets key presses, but Android would still highlight it.
            isFocusable = false
            enableDismissal(if (dismissAll) "Remove all bubbles" else "Remove bubble", dismiss)
        }

        private fun dockY(right: Boolean, position: Float): Float {
            val other = avoided()?.takeIf { it.rightEdge == right }
            val free = if (other == null) {
                position
            } else {
                clearPosition(position, other.verticalPosition, 2 * inset / travel)
            }
            return dockY(screenHeight, inset, free)
        }

        fun attach() {
            if (busy) return
            reposition()
            if (parent == null) windows.addView(this@DockedBubble, window)
        }

        fun hide() {
            stopTracking()
            if (parent != null) windows.removeViewImmediate(this@DockedBubble)
        }

        private fun stopTracking() {
            tracking = false
            dragging = false
            reset()
        }

        fun reposition() {
            stopTracking()
            screen = windows.safeArea()
            val middle = maxOf(inset, reach * density)
            window.width = ((BUBBLE_DIAMETER + reach - DOCK_REACH) * density).roundToInt()
            window.height = (middle * 2).roundToInt()
            window.x = if (rightEdge) screenWidth - window.width else 0
            window.y = (dockY - middle).roundToInt()
            place(dockX - window.x, middle, rightEdge)
            if (parent != null) windows.updateViewLayout(this@DockedBubble, window)
            onPlaced()
        }

        fun captureAnchor() {
            val location = IntArray(2)
            getLocationOnScreen(location)
            home().anchor.set(location[0] + dockX - window.x, location[1] + window.height / 2f)
        }

        fun detectTap(event: MotionEvent): Boolean {
            if (dragging && !tracking) return false
            touch.track(event)
            var tapped = false
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = event.rawX
                    downY = event.rawY
                    startX = dockX
                    startY = dockY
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
                    if (dragging) dockAt(event)
                }
            }
            return tapped
        }

        private fun moveOrRelease(event: MotionEvent): Boolean {
            val dx = event.rawX - downX
            val dy = event.rawY - downY
            if (exceedsSlop(dx, dy, slop)) moved = true
            if (moved && !dragging) {
                startDrag()
                if (event.actionMasked == MotionEvent.ACTION_MOVE) touch.awaitHold(event) {}
            }
            if (dragging) follow(startX + dx, startY + dy)
            if (event.actionMasked != MotionEvent.ACTION_UP) return false
            tracking = false
            when {
                moved -> dockAfterDrag(event, dx, dy)
                dragging -> reposition()
            }
            return !moved
        }

        private fun startDrag() {
            dragging = true
            window.width = screenWidth
            window.height = screenHeight
            window.x = 0
            window.y = 0
            windows.updateViewLayout(this@DockedBubble, window)
            place(startX, startY, rightEdge)
            val purpose = if (hangsUp) DropPurpose.HANG_UP else DropPurpose.removing(dismissAll)
            begin(screenWidth, screenHeight, purpose)
            onPlaced()
        }

        private fun dockAfterDrag(event: MotionEvent, dx: Float, dy: Float) {
            val speedY = velocity.yVelocity / density
            val right = dockOnRight(
                (startX + dx) / density,
                screenWidth / density,
                dx / density,
                velocity.xVelocity / density,
                speedY
            )
            val carry = verticalCarry(speedY) * density
            val position = ((startY + dy + carry - inset) / travel).coerceIn(0f, 1f)
            dockAt(event, right, position)
        }

        private fun dockAt(
            event: MotionEvent,
            right: Boolean = rightEdge,
            position: Float = verticalPosition
        ) {
            val x = dockX(screenWidth, density, right)
            val y = dockY(right, position)
            finish(event, x, y, right) { remove ->
                dragging = false
                if (remove) {
                    dismiss()
                    return@finish
                }
                home().moveTo(right, position)
                show()
            }
        }
    }
}
