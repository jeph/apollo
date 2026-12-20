package io.jeph.apollo.overlay

import android.content.Context
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.os.Build
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowInsets
import android.view.WindowManager
import android.view.WindowManager.LayoutParams
import android.widget.Button
import kotlin.math.roundToInt

internal class CollapsedBubble : BubbleTrail {
    private val dock: BubbleDock?

    constructor(context: Context) : super(context) {
        dock = null
    }

    constructor(
        context: Context,
        type: Int,
        preferences: OverlayPreferences,
        dismiss: () -> Unit
    ) : super(context) {
        dock = BubbleDock(type, preferences, dismiss)
        enableDismissal("Remove all bubbles", dismiss)
    }

    fun show() = checkNotNull(dock).show()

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
        return if (activeDock.detectTap(event)) super.performClick() else true
    }

    private inner class BubbleDock(
        type: Int,
        private val preferences: OverlayPreferences,
        private val dismiss: () -> Unit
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
        private var screenWidth = 0
        private var screenHeight = 0
        private var rightEdge by preferences::rightEdge
        private var verticalPosition by preferences::verticalPosition
        private var downX = 0f
        private var downY = 0f
        private var startX = 0f
        private var startY = 0f
        private var tracking = false
        private var dragging = false
        private var moved = false
        private val inset get() = DOCK_INSET * density
        private val dockX get() = dockX(screenWidth, density, rightEdge)
        private val dockY get() = dockY(screenHeight, inset, verticalPosition)

        fun show() {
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
            if (dragging || tracking) return
            faces(front, preferences.dark, unread, trailFollowers(front, preferences.threads))
            reposition()
            if (parent == null) windows.addView(this@CollapsedBubble, window)
        }

        fun hide() {
            stopTracking()
            if (parent != null) windows.removeViewImmediate(this@CollapsedBubble)
        }

        private fun stopTracking() {
            tracking = false
            dragging = false
            reset()
        }

        fun reposition() {
            stopTracking()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val bounds = windows.currentWindowMetrics
                val types = WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()
                window.setFitInsetsTypes(types)
                window.setFitInsetsIgnoringVisibility(true)
                val insets = bounds.windowInsets.getInsetsIgnoringVisibility(types)
                screenWidth = bounds.bounds.width() - insets.left - insets.right
                screenHeight = bounds.bounds.height() - insets.top - insets.bottom
            } else {
                val metrics = resources.displayMetrics
                screenWidth = metrics.widthPixels
                screenHeight = metrics.heightPixels
            }
            window.width = (BUBBLE_DIAMETER * density).roundToInt()
            window.height = (inset * 2).roundToInt()
            window.x = if (rightEdge) screenWidth - window.width else 0
            window.y = (dockY - inset).roundToInt()
            place(dockX - window.x, inset, rightEdge)
            if (parent != null) windows.updateViewLayout(this@CollapsedBubble, window)
        }

        fun captureAnchor() {
            val location = IntArray(2)
            getLocationOnScreen(location)
            preferences.anchor.set(location[0] + dockX - window.x, location[1] + inset)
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
            windows.updateViewLayout(this@CollapsedBubble, window)
            place(startX, startY, rightEdge)
            begin(screenWidth, screenHeight, dismissAll = true)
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
            val travel = (screenHeight - 2 * inset).coerceAtLeast(1f)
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
            val y = dockY(screenHeight, inset, position)
            finish(event, x, y, right) { remove ->
                dragging = false
                if (remove) {
                    dismiss()
                    return@finish
                }
                rightEdge = right
                verticalPosition = position
                show()
            }
        }
    }
}
