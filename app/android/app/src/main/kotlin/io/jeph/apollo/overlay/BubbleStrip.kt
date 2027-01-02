package io.jeph.apollo.overlay

import android.content.Context
import android.graphics.Path
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.ShapeDrawable
import android.graphics.drawable.shapes.PathShape
import android.os.SystemClock
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.isVisible
import io.jeph.apollo.agent.agentName
import kotlin.math.abs

class BubbleStrip(context: Context) : FrameLayout(context) {
    private val row = BubbleRow(context)
    private val diameter = row.diameter
    private val edge = row.edge
    private val pointerWidth = bubblePixels(24)
    private val pointerHeight = bubblePixels(8)
    private val badgeOverhang = bubblePixels(BADGE_OVERHANG)
    private val scroll = HorizontalScrollView(context).apply {
        isFillViewport = true
        clipChildren = false
        isHorizontalScrollBarEnabled = false
        addView(row, LayoutParams(LayoutParams.WRAP_CONTENT, diameter))
        setOnScrollChangeListener { _, _, _, _, _ -> alignIndicators() }
    }
    private val pointer = View(context).apply {
        val path = Path().apply {
            moveTo(0f, 8f)
            cubicTo(5f, 8f, 8f, 0f, 12f, 0f)
            cubicTo(16f, 0f, 19f, 8f, 24f, 8f)
            close()
        }
        background = ShapeDrawable(PathShape(path, 24f, 8f))
    }
    private val badge = TextView(context).apply {
        setTextSize(TypedValue.COMPLEX_UNIT_DIP, BADGE_TEXT_SIZE)
        setTypeface(null, Typeface.BOLD)
        gravity = Gravity.CENTER
        includeFontPadding = false
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        minWidth = bubblePixels(BADGE_HEIGHT)
        val padding = bubblePixels(BADGE_PADDING)
        setPadding(padding, 0, padding, 0)
    }
    private val trail = BubbleTrail(context).apply {
        visibility = INVISIBLE
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }
    private var drag: DragGesture? = null
    private var unread = -1
    private var revealSelection = false

    init {
        clipChildren = false
        val left = Gravity.getAbsoluteGravity(Gravity.START, LAYOUT_DIRECTION_LTR)
        addView(scroll, LayoutParams(LayoutParams.WRAP_CONTENT, diameter, left))
        addView(pointer, pointerWidth, pointerHeight)
        addView(badge, LayoutParams.WRAP_CONTENT, bubblePixels(BADGE_HEIGHT))
        addView(trail, LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)
    }

    constructor(
        context: Context,
        rightEdge: Boolean,
        onSelect: (String?) -> Unit,
        onClose: (String) -> Unit,
        onDrag: (Boolean) -> Unit
    ) : this(context) {
        row.configure(rightEdge, onSelect, onClose)
        drag = DragGesture(onClose, onDrag)
    }

    internal fun render(threads: List<BubbleFace>, selected: String?, unread: Int, dark: Boolean) {
        val rebuild = row.needsRebuild(threads, dark)
        if (rebuild) {
            drag?.cancelPendingDrag()
            row.rebuild(threads, dark)
            val panelColor = if (dark) 0xff1e1e2e.toInt() else 0xffeff1f5.toInt()
            pointer.background.setTint(panelColor)
            badge.background = GradientDrawable().apply {
                cornerRadius = bubblePixels(BADGE_RADIUS).toFloat()
                setColor(badgeFill(dark))
            }
            badge.setTextColor(badgeInk(dark))
        } else {
            row.update(threads)
        }
        if (rebuild || this.unread != unread) updateUnread(unread)
        if (!rebuild && row.active?.tag == selected) return
        row.select(selected)
        revealSelection = true
        requestLayout()
    }

    private fun updateUnread(unread: Int) {
        this.unread = unread
        badge.isVisible = row.launcher.isVisible && unread > 0
        badge.text = badgeText(unread)
        row.launcher.contentDescription = if (unread > 0) {
            "${context.agentName}, all conversations, $unread unread"
        } else {
            "${context.agentName}, all conversations"
        }
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        if (scroll.layoutParams.width == LayoutParams.WRAP_CONTENT) {
            val types = WindowInsetsCompat.Type.systemBars() or
                WindowInsetsCompat.Type.displayCutout()
            val safe = ViewCompat.getRootWindowInsets(this)?.getInsets(types)
            val left = safe?.left ?: 0
            val top = (safe?.top ?: 0) + diameter + 2 * row.gap
            position(left, top, MeasureSpec.getSize(widthMeasureSpec) - left - (safe?.right ?: 0))
        }
        super.onMeasure(widthMeasureSpec, heightMeasureSpec)
    }

    fun position(panelLeft: Int, panelTop: Int, panelWidth: Int) {
        val params = scroll.layoutParams as LayoutParams
        if (params.leftMargin != panelLeft || params.width != panelWidth) {
            params.leftMargin = panelLeft
            params.width = panelWidth
            scroll.layoutParams = params
            scroll.clipBounds = Rect(0, -edge, panelWidth, diameter + edge)
            revealSelection = true
        }
        scroll.y = (panelTop - row.gap - diameter).toFloat()
        badge.y = scroll.y - badgeOverhang
        pointer.y = (panelTop - pointerHeight).toFloat()
    }

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        super.onLayout(changed, left, top, right, bottom)
        val active = row.active ?: return
        if (revealSelection || changed) {
            val x = scroll.scrollX.coerceAtLeast(active.right + edge - scroll.width)
                .coerceAtMost(active.left - edge)
            scroll.scrollTo(x, 0)
            revealSelection = false
        }
        alignIndicators()
    }

    val selectedX get() = bubbleCenterX(requireNotNull(row.active))
    val selectedY get() = scroll.y + diameter / 2f

    fun spread(progress: Float) {
        row.spread(progress)
        alignIndicators(progress)
    }

    private fun alignIndicators(progress: Float = 1f) {
        val active = row.active ?: return
        val start = scroll.left + row.left - scroll.scrollX
        val center = start + active.left + diameter / 2f
        val margin = edge + diameter / 2f
        pointer.x = center - pointerWidth / 2f
        pointer.alpha = if (center in (scroll.left + margin)..(scroll.right - margin)) {
            progress
        } else {
            0f
        }
        val launcher = row.launcher
        val offset = if (row.rightEdge) -badgeOverhang else diameter + badgeOverhang - badge.width
        badge.x = start + launcher.x + offset
        badge.alpha = when {
            badge.x < scroll.left || badge.x + badge.width > scroll.right -> 0f
            active === launcher -> 1f
            else -> progress
        }
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        val gesture = drag ?: return super.dispatchTouchEvent(event)
        return when {
            gesture.returning -> true

            event.actionMasked == MotionEvent.ACTION_DOWN ->
                gesture.prepare(event) && super.dispatchTouchEvent(event)

            else -> gesture.handle(event) || super.dispatchTouchEvent(event)
        }
    }

    private fun bubbleCenterX(bubble: View) =
        scroll.x + row.x + bubble.x - scroll.scrollX + diameter / 2f

    override fun onDetachedFromWindow() {
        drag?.end()
        super.onDetachedFromWindow()
    }

    private inner class DragGesture(
        private val onClose: (String) -> Unit,
        private val onDrag: (Boolean) -> Unit
    ) {
        private val slop = ViewConfiguration.get(context).scaledTouchSlop
        private var candidate: View? = null
        private var downX = 0f
        private var downY = 0f
        private var moved = false
        var returning = false
            private set

        fun prepare(event: MotionEvent): Boolean {
            downX = event.x
            downY = event.y
            moved = false
            val bubble = bubbleAt(downX, downY) ?: return false
            candidate = bubble.takeIf { it.tag != null }
            trail.touch.track(event)
            trail.drag.hold.cancel()
            if (candidate != null) {
                trail.touch.whenHeld {
                    trail.drag.hold.end()
                    if (trail.visibility != VISIBLE) start(bubble)
                }
                trail.drag.hold.await(event.rawX, event.rawY)
            }
            return true
        }

        private fun bubbleAt(x: Float, y: Float): View? {
            val insideRow = y >= scroll.y && y < scroll.y + diameter
            val insideViewport = x >= scroll.left && x < scroll.right
            if (!insideRow || !insideViewport) return null
            return row.bubbleAt(x - scroll.left - row.left + scroll.scrollX)
        }

        fun handle(event: MotionEvent): Boolean {
            val bubble = candidate ?: return false
            trail.touch.track(event)
            val moves = event.actionMasked == MotionEvent.ACTION_MOVE
            trail.drag.hold.track(event.rawX, event.rawY, moves)
            if (exceedsSlop(event.x - downX, event.y - downY, slop)) moved = true
            if (trail.visibility != VISIBLE && shouldDrag(event)) start(bubble)
            val dragging = trail.isVisible
            if (dragging) follow(bubble, event)
            return dragging
        }

        private fun shouldDrag(event: MotionEvent): Boolean {
            val dx = abs(event.x - downX)
            val dy = abs(event.y - downY)
            val moving = event.actionMasked == MotionEvent.ACTION_MOVE ||
                event.actionMasked == MotionEvent.ACTION_UP
            if (moving && dy > slop && dy > dx) return true
            if (!moving || dx > slop) end()
            return false
        }

        private fun start(bubble: View) {
            val now = SystemClock.uptimeMillis()
            val cancel = MotionEvent.obtain(now, now, MotionEvent.ACTION_CANCEL, downX, downY, 0)
            super@BubbleStrip.dispatchTouchEvent(cancel)
            cancel.recycle()
            val visible = Rect()
            getWindowVisibleDisplayFrame(visible)
            val location = IntArray(2)
            getLocationOnScreen(location)
            val bottom = minOf(height, visible.bottom - location[1])
            row.populateTrail(trail, bubble, unread)
            val x = bubbleCenterX(bubble)
            trail.place(x, selectedY, x > width / 2)
            trail.begin(
                width / 2f,
                bottom.toFloat(),
                DropPurpose.removing(all = bubble === row.launcher)
            )
            trail.visibility = VISIBLE
            bubble.visibility = INVISIBLE
            if (bubble === row.launcher) badge.visibility = INVISIBLE
            pointer.visibility = INVISIBLE
            onDrag(true)
        }

        private fun follow(bubble: View, event: MotionEvent) {
            val x = bubbleCenterX(bubble)
            val y = selectedY
            trail.follow(x + event.x - downX, y + event.y - downY)
            if (event.actionMasked == MotionEvent.ACTION_MOVE) return
            if (event.actionMasked == MotionEvent.ACTION_UP && !moved) {
                end()
                bubble.performClick()
                return
            }
            letGo(bubble, event, x, y)
        }

        /** The bubble goes into the X or back to its place in the row. */
        private fun letGo(bubble: View, event: MotionEvent, x: Float, y: Float) {
            returning = true
            val id = bubble.tag as String
            val right = x > width / 2
            val isThrown = event.actionMasked == MotionEvent.ACTION_UP
            val speedX = if (isThrown) trail.touch.speedX else 0f
            val speedY = if (isThrown) trail.touch.speedY else 0f
            if (isThrown && trail.drag.letGo(event.rawY, speedX, speedY)) {
                trail.finish(flight = null, right) {
                    end()
                    if (id.isEmpty()) onClose(id)
                }
                if (id.isNotEmpty()) onClose(id)
                return
            }
            trail.drag.cancel()
            val density = resources.displayMetrics.density
            val release =
                Release(trail.centerX, trail.centerY, speedX / density, speedY / density)
            trail.finish(release.backTo(x / density, y / density), right, ::end)
        }

        fun cancelPendingDrag() {
            if (!returning) end()
        }

        fun end() {
            candidate?.visibility = VISIBLE
            candidate = null
            trail.reset()
            if (trail.visibility != VISIBLE) return
            returning = false
            trail.visibility = INVISIBLE
            badge.isVisible = unread > 0
            pointer.visibility = VISIBLE
            onDrag(false)
        }
    }
}
