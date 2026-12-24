package io.jeph.apollo.overlay

import android.content.Context
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.graphics.PointF
import android.graphics.Rect
import android.os.Build
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.view.WindowManager.LayoutParams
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

internal class CollapsedBubble : DockedBubble {
    private val preferences: OverlayPreferences?

    constructor(context: Context) : super(context) {
        preferences = null
    }

    constructor(
        context: Context,
        type: Int,
        preferences: OverlayPreferences,
        dismiss: () -> Unit
    ) : super(context) {
        this.preferences = preferences
        dock = BubbleDock(type, preferences::dock, dismissAll = true, dismiss)
    }

    override fun show() {
        val preferences = checkNotNull(preferences)
        val unread = preferences.count
        val selected = preferences.front
        val front = if (selected.id != null && preferences.pendingReply(selected.id)) {
            selected.copy(status = BubbleStatus.UNREAD)
        } else {
            selected
        }
        contentDescription = buildString {
            append("Open ${front.title}")
            if (front.status == BubbleStatus.WORKING) append(", working")
            if (unread > 0) append(", $unread unread")
        }
        if (busy) return
        faces(front, preferences.dark, unread, trailFollowers(front, preferences.threads))
        super.show()
        preferences.onBubbleChanged?.invoke()
    }
}

internal abstract class DockedBubble(context: Context) : BubbleTrail(context) {
    protected var dock: BubbleDock? = null
    protected val busy get() = checkNotNull(dock).busy
    val center get() = checkNotNull(dock).center

    protected open val ignoresTouch get() = false
    protected open val hangsUp get() = false

    /** Where the bubble is on the screen right now, also while it is dragged. */
    protected val spot get() = checkNotNull(dock).spot

    open fun show() = checkNotNull(dock).attach()

    fun hide() = checkNotNull(dock).hide()

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        dock?.reposition()
    }

    override fun getAccessibilityClassName(): CharSequence = Button::class.java.name

    override fun performClick(): Boolean {
        dock?.captureAnchor()
        return super.performClick()
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        val activeDock = dock ?: return super.onTouchEvent(event)
        if (ignoresTouch) event.action = MotionEvent.ACTION_CANCEL
        return if (activeDock.detectTap(event)) onTap(event) else true
    }

    /** A tap that ended with [release]. */
    protected open fun onTap(release: MotionEvent) = super.performClick()

    protected inner class BubbleDock(
        type: Int,
        private val home: () -> DockPlace,
        private val dismissAll: Boolean,
        private val dismiss: () -> Unit,
        private val avoided: () -> DockPlace? = { null }
    ) {
        private val windows = requireNotNull(context.getSystemService(WindowManager::class.java))
        private val window = LayoutParams(
            type,
            LayoutParams.FLAG_NOT_FOCUSABLE or LayoutParams.FLAG_HARDWARE_ACCELERATED,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.getAbsoluteGravity(
                Gravity.TOP or Gravity.START,
                View.LAYOUT_DIRECTION_LTR
            )
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                setCanPlayMoveAnimation(false)
            }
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
        private var dragging = false
        private var moved = false
        private val inset get() = DOCK_INSET * density
        private val dockX get() = dockX(screenWidth, density, rightEdge)
        private val dockY get() = dockY(rightEdge, verticalPosition)
        private val travel get() = (screenHeight - 2 * inset).coerceAtLeast(1f)
        val busy get() = dragging || tracking
        val center: PointF
            get() {
                screen = windows.safeArea(resources)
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
            screen = windows.safeArea(resources)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                window.setFitInsetsTypes(SAFE_AREA)
                window.setFitInsetsIgnoringVisibility(true)
            }
            window.width = (BUBBLE_DIAMETER * density).roundToInt()
            window.height = (inset * 2).roundToInt()
            window.x = if (rightEdge) screenWidth - window.width else 0
            window.y = (dockY - inset).roundToInt()
            place(dockX - window.x, inset, rightEdge)
            if (parent != null) windows.updateViewLayout(this@DockedBubble, window)
        }

        fun captureAnchor() {
            val location = IntArray(2)
            getLocationOnScreen(location)
            home().anchor.set(location[0] + dockX - window.x, location[1] + inset)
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
            if (moved && !dragging) startDrag()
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
