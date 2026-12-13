package io.jeph.apollo.overlay

import android.content.Context
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.os.Build
import android.view.Gravity
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.view.WindowInsets
import android.view.WindowManager
import android.view.WindowManager.LayoutParams
import android.widget.Button
import kotlin.math.roundToInt

internal class CollapsedBubble(
    context: Context,
    type: Int,
    private val preferences: OverlayPreferences,
    private val dismiss: () -> Unit,
) : BubbleTrail(context) {
    private val windows = requireNotNull(context.getSystemService(WindowManager::class.java))
    private val window = LayoutParams(
        type,
        LayoutParams.FLAG_NOT_FOCUSABLE or LayoutParams.FLAG_HARDWARE_ACCELERATED,
        PixelFormat.TRANSLUCENT,
    ).apply {
        gravity = Gravity.TOP or Gravity.LEFT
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
    private val inset get() = DOCK_INSET * density
    private val dockX get() = dockX(screenWidth, density, rightEdge)
    private val dockY get() = dockY(screenHeight, inset, verticalPosition)

    init {
        enableDismissal("Remove all bubbles", dismiss)
    }

    fun show() {
        val unread = preferences.count
        val front = preferences.front
        val action = "Open ${front.title}"
        contentDescription = if (unread > 0) "$action, $unread unread" else action
        if (dragging || tracking) return
        faces(front, preferences.dark, preferences.threads, unread)
        reposition()
        if (parent == null) windows.addView(this, window)
    }

    fun hide() {
        tracking = false
        dragging = false
        reset()
        if (parent != null) windows.removeViewImmediate(this)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        reposition()
    }

    private fun reposition() {
        tracking = false
        dragging = false
        reset()
        val metrics = resources.displayMetrics
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = windows.currentWindowMetrics
            val types = WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()
            window.setFitInsetsTypes(types)
            window.setFitInsetsIgnoringVisibility(true)
            val insets = bounds.windowInsets.getInsetsIgnoringVisibility(types)
            screenWidth = bounds.bounds.width() - insets.left - insets.right
            screenHeight = bounds.bounds.height() - insets.top - insets.bottom
        } else {
            screenWidth = metrics.widthPixels
            screenHeight = metrics.heightPixels
        }
        window.width = (BUBBLE_DIAMETER * density).roundToInt()
        window.height = (inset * 2).roundToInt()
        window.x = if (rightEdge) screenWidth - window.width else 0
        window.y = (dockY - inset).roundToInt()
        place(dockX - window.x, inset, rightEdge)
        if (parent != null) windows.updateViewLayout(this, window)
    }

    override fun getAccessibilityClassName(): CharSequence = Button::class.java.name

    override fun performClick(): Boolean {
        val location = IntArray(2)
        getLocationOnScreen(location)
        preferences.anchor.set(location[0] + dockX - window.x, location[1] + inset)
        return super.performClick()
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (dragging && !tracking) return true
        track(event)
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = event.rawX
                downY = event.rawY
                startX = dockX
                startY = dockY
                tracking = true
                awaitHold(event) { if (!dragging) startDrag() }
            }
            MotionEvent.ACTION_MOVE, MotionEvent.ACTION_UP -> {
                if (!tracking) return true
                val dx = event.rawX - downX
                val dy = event.rawY - downY
                if (!dragging && dx * dx + dy * dy > slop * slop) startDrag()
                if (dragging) follow(startX + dx, startY + dy)
                if (event.actionMasked == MotionEvent.ACTION_UP) {
                    tracking = false
                    if (!dragging) return performClick()
                    val right = dockOnRight(
                        (startX + dx) / density,
                        screenWidth / density,
                        dx / density,
                        velocity.xVelocity / density,
                        velocity.yVelocity / density,
                    )
                    val travel = (screenHeight - 2 * inset).coerceAtLeast(1f)
                    val carry = verticalCarry(velocity.yVelocity / density) * density
                    val position = ((startY + dy + carry - inset) / travel).coerceIn(0f, 1f)
                    dock(event, right, position)
                }
            }
            MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_POINTER_DOWN -> {
                tracking = false
                if (dragging) dock(event)
            }
        }
        return true
    }

    private fun startDrag() {
        dragging = true
        window.width = screenWidth
        window.height = screenHeight
        window.x = 0
        window.y = 0
        windows.updateViewLayout(this, window)
        place(startX, startY, rightEdge)
        begin(screenWidth, screenHeight)
    }

    private fun dock(
        event: MotionEvent,
        right: Boolean = rightEdge,
        position: Float = verticalPosition,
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
