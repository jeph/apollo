package io.jeph.apollo.overlay

import android.animation.ValueAnimator
import android.content.Context
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Typeface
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

internal class CollapsedBubble(context: Context, type: Int) : View(context) {
    private val windows = requireNotNull(context.getSystemService(WindowManager::class.java))
    private val window = LayoutParams(
        type,
        LayoutParams.FLAG_NOT_FOCUSABLE,
        PixelFormat.TRANSLUCENT,
    ).apply {
        gravity = Gravity.TOP or Gravity.LEFT
    }
    private val slop = ViewConfiguration.get(context).scaledTouchSlop
    private var maxX = 0
    private var maxY = 0
    private var rightEdge = true
    private var verticalPosition = 0.47f
    private var downX = 0f
    private var downY = 0f
    private var startX = 0
    private var startY = 0
    private var tracking = false
    private var dragging = false
    private var snap: ValueAnimator? = null

    private val disc = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        setShadowLayer(10f, 0f, 5f, 0x48000000)
    }
    private val rim = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 1f
        color = 0x2ECDD6F4
    }
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = Typeface.DEFAULT_BOLD
        textSize = 12.5f
        textAlign = Paint.Align.CENTER
        color = 0xFF11111B.toInt()
    }
    private var unread = -1
    private var badge = ""

    init {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) setLayerType(LAYER_TYPE_SOFTWARE, null)
    }

    fun show(count: Int) {
        if (unread != count) {
            unread = count
            badge = if (count > 99) "99+" else count.toString()
            contentDescription = if (count > 0) "Open Apollo, $count unread" else "Open Apollo"
            invalidate()
        }
        if (parent != null) return
        reposition()
        windows.addView(this, window)
    }

    fun hide() {
        tracking = false
        snap?.cancel()
        if (parent != null) windows.removeViewImmediate(this)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        reposition()
    }

    private fun reposition() {
        tracking = false
        snap?.cancel()
        val metrics = resources.displayMetrics
        window.width = (84 * metrics.density).roundToInt()
        window.height = (80 * metrics.density).roundToInt()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = windows.currentWindowMetrics
            val types = WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()
            window.setFitInsetsTypes(types)
            window.setFitInsetsIgnoringVisibility(true)
            val insets = bounds.windowInsets.getInsetsIgnoringVisibility(types)
            maxX = bounds.bounds.width() - insets.left - insets.right - window.width
            maxY = bounds.bounds.height() - insets.top - insets.bottom - window.height
        } else {
            maxX = metrics.widthPixels - window.width
            maxY = metrics.heightPixels - window.height
        }
        maxX = maxX.coerceAtLeast(0)
        maxY = maxY.coerceAtLeast(0)
        window.x = if (rightEdge) maxX else 0
        window.y = (maxY * verticalPosition).roundToInt()
        if (parent != null) windows.updateViewLayout(this, window)
    }

    override fun getAccessibilityClassName(): CharSequence = Button::class.java.name

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                snap?.cancel()
                downX = event.rawX
                downY = event.rawY
                startX = window.x
                startY = window.y
                tracking = true
                dragging = false
            }
            MotionEvent.ACTION_MOVE, MotionEvent.ACTION_UP -> {
                if (!tracking) return true
                dragTo(event.rawX - downX, event.rawY - downY)
                if (event.actionMasked == MotionEvent.ACTION_UP) {
                    tracking = false
                    if (dragging) dock() else performClick()
                }
            }
            MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_POINTER_DOWN -> {
                if (tracking) dock()
                tracking = false
            }
        }
        return true
    }

    override fun performClick(): Boolean {
        if (window.x != 0 && window.x != maxX) reposition()
        return super.performClick()
    }

    private fun dragTo(dx: Float, dy: Float) {
        if (!dragging && dx * dx + dy * dy <= slop * slop) return
        dragging = true
        move(
            (startX + dx.roundToInt()).coerceIn(0, maxX),
            (startY + dy.roundToInt()).coerceIn(0, maxY),
        )
    }

    private fun move(x: Int, y: Int) {
        if (window.x == x && window.y == y) return
        window.x = x
        window.y = y
        windows.updateViewLayout(this, window)
    }

    private fun dock() {
        rightEdge = window.x >= maxX / 2
        if (maxY > 0) verticalPosition = window.y.toFloat() / maxY
        invalidate()
        val edge = if (rightEdge) maxX else 0
        if (window.x == edge) return
        snap = ValueAnimator.ofInt(window.x, edge).apply {
            duration = 180
            addUpdateListener { move(it.animatedValue as Int, window.y) }
            start()
        }
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val density = resources.displayMetrics.density
        canvas.scale(density, density)
        canvas.translate(if (rightEdge) 46f else 38f, 38f)
        val inward = if (rightEdge) -1f else 1f
        disc.color = 0xFF45475A.toInt()
        drawDisc(canvas, inward * 15f, 23.52f)
        drawDisc(canvas, inward * 8f, 25.76f)
        disc.color = 0xFF1E1E2E.toInt()
        drawDisc(canvas, 0f, 28f)
        fill.color = 0xFF26273A.toInt()
        canvas.drawCircle(0f, 0f, 18f, fill)
        fill.color = 0xFFCBA6F7.toInt()
        canvas.drawCircle(0f, 0f, 12f, fill)
        if (unread <= 0) return
        val width = maxOf(24f, text.measureText(badge) + 14f)
        canvas.drawRoundRect(32f - width, -32f, 32f, -8f, 12f, 12f, fill)
        canvas.drawText(badge, 32f - width / 2, -20f - (text.ascent() + text.descent()) / 2, text)
    }

    private fun drawDisc(canvas: Canvas, x: Float, radius: Float) {
        canvas.drawCircle(x, 0f, radius, disc)
        canvas.drawCircle(x, 0f, radius + 0.5f, rim)
    }
}
