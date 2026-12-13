package io.jeph.apollo.overlay

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Path
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.LayerDrawable
import android.graphics.drawable.RippleDrawable
import android.graphics.drawable.ShapeDrawable
import android.graphics.drawable.shapes.PathShape
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.widget.Button
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.abs
import kotlin.math.roundToInt

class BubbleStrip(
    context: Context,
    private val rightEdge: Boolean,
    private val onSelect: (String?) -> Unit,
    private val onClose: (String) -> Unit,
    private val onDrag: (Boolean) -> Unit,
) : FrameLayout(context) {
    private val diameter = dp(56)
    private val gap = dp(12)
    private val edge = dp(16)
    private val pointerWidth = dp(24)
    private val pointerHeight = dp(8)
    private val slop = ViewConfiguration.get(context).scaledTouchSlop
    private val row = LinearLayout(context).apply {
        isBaselineAligned = false
        layoutDirection = LAYOUT_DIRECTION_LTR
        gravity = if (rightEdge) Gravity.RIGHT else Gravity.LEFT
        clipChildren = false
        clipToPadding = false
        setPadding(edge, 0, edge, 0)
    }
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
    private val badge = label(12.5f).apply {
        setTypeface(null, Typeface.BOLD)
        minWidth = dp(24)
        setPadding(dp(7), 0, dp(7), 0)
    }
    private val trail = BubbleTrail(context).apply {
        visibility = INVISIBLE
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }
    private var returning = false
    private var threads = emptyList<BubbleThread>()
    private var dark = false
    private var unread = -1
    private var selected: View? = null
    private var revealSelection = false
    private var candidate: View? = null
    private var downX = 0f
    private var downY = 0f

    init {
        clipChildren = false
        addView(scroll, LayoutParams(LayoutParams.WRAP_CONTENT, diameter, Gravity.LEFT))
        addView(pointer, pointerWidth, pointerHeight)
        addView(badge, LayoutParams.WRAP_CONTENT, dp(24))
        addView(trail, LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)
    }

    fun render(threads: List<BubbleThread>, selected: String?, unread: Int, dark: Boolean) {
        val rebuild = row.childCount == 0 || this.dark != dark || this.threads != threads
        if (rebuild) {
            if (!returning) endDrag()
            this.dark = dark
            this.threads = threads
            row.removeAllViews()
            addBubble("", "Apollo", "")
            for (thread in threads) {
                addBubble(thread.id, thread.title, thread.glyph)
            }
            addBubble(null, "New conversation", "+")
            pointer.background.setTint(panelColor)
            badge.background = rounded(accent, dp(12))
            badge.setTextColor(if (dark) 0xff11111b.toInt() else Color.WHITE)
        }
        if (rebuild || this.unread != unread) {
            this.unread = unread
            badge.visibility = if (trail.visibility != VISIBLE && unread > 0) VISIBLE else GONE
            badge.text = if (unread > 99) "99+" else unread.toString()
            launcher.contentDescription = if (unread > 0) {
                "Apollo, all conversations, $unread unread"
            } else {
                "Apollo, all conversations"
            }
        }
        if (!rebuild && this.selected?.tag == selected) return
        val index = when (selected) {
            null -> row.childCount - 1
            "" -> 0
            else -> threads.indexOfFirst { it.id == selected } + 1
        }
        this.selected?.isSelected = false
        this.selected = bubbleAtIndex(index).apply { isSelected = true }
        revealSelection = true
        requestLayout()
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
        scroll.y = (panelTop - gap - diameter).toFloat()
        badge.y = scroll.y - dp(4)
        pointer.y = (panelTop - pointerHeight).toFloat()
    }

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        super.onLayout(changed, left, top, right, bottom)
        val active = selected ?: return
        if (revealSelection || changed) {
            val x = scroll.scrollX.coerceAtLeast(active.right + edge - scroll.width)
                .coerceAtMost(active.left - edge)
            scroll.scrollTo(x, 0)
            revealSelection = false
        }
        alignIndicators()
    }

    private fun bubbleAtIndex(index: Int): View =
        row.getChildAt(if (rightEdge) row.childCount - 1 - index else index)

    private val launcher get() = bubbleAtIndex(0)
    val launcherX get() = bubbleCenterX(launcher)
    val launcherY get() = scroll.y + diameter / 2f

    fun spread(progress: Float) {
        val home = launcher
        for (index in 1 until row.childCount) {
            val face = bubbleAtIndex(index)
            face.translationX = (home.left - face.left) * (1f - progress)
            face.alpha = progress
        }
        pointer.alpha = progress
    }

    private fun alignIndicators() {
        val active = selected ?: return
        val start = scroll.left + row.left - scroll.scrollX
        val center = start + active.left + diameter / 2f
        val margin = edge + diameter / 2f
        pointer.x = center - pointerWidth / 2f
        pointer.alpha = if (center in (scroll.left + margin)..(scroll.right - margin)) 1f else 0f
        badge.x = (start + launcher.right + dp(4) - badge.width).toFloat()
        badge.alpha = if (badge.x >= scroll.left && badge.x + badge.width <= scroll.right) 1f else 0f
    }

    private fun addBubble(id: String?, description: String, glyph: String) {
        val fill = when (id) {
            "" -> LAUNCHER_FILL
            null -> if (dark) 0xff2b2c3f.toInt() else 0xffdce0e8.toInt()
            else -> if (dark) 0xff45475a.toInt() else 0xff4c4f69.toInt()
        }
        val ink = if (id == null) {
            if (dark) 0xffa6adc8.toInt() else 0xff6c6f85.toInt()
        } else {
            if (dark) 0xffcdd6f4.toInt() else 0xffeff1f5.toInt()
        }
        val rim = if (dark) 0x2ecdd6f4 else 0x2e4c4f69
        val disc = circle(fill, rim, dp(1))
        val face = if (id == "") {
            val halo = circle(LAUNCHER_HALO)
            LayerDrawable(arrayOf(disc, halo, circle(LAUNCHER_ACCENT))).apply {
                setLayerGravity(1, Gravity.CENTER)
                setLayerSize(1, dp(36), dp(36))
                setLayerGravity(2, Gravity.CENTER)
                setLayerSize(2, dp(24), dp(24))
            }
        } else {
            disc
        }
        val bubble = Button(context, null, 0).apply {
            tag = id
            text = glyph
            contentDescription = description
            gravity = Gravity.CENTER
            includeFontPadding = false
            setTextSize(TypedValue.COMPLEX_UNIT_DIP, if (id == null) 30f else 21f)
            if (id != null) setTypeface(null, Typeface.BOLD)
            setTextColor(ink)
            background = RippleDrawable(ColorStateList.valueOf(rim), face, null)
            elevation = dp(6).toFloat()
            isFocusable = true
            setOnClickListener { onSelect(id) }
            if (id != null) {
                val action = if (id.isEmpty()) "Remove all bubbles" else "Remove bubble"
                enableDismissal(action) { onClose(id) }
            }
        }
        val params = LinearLayout.LayoutParams(diameter, diameter)
        if (row.childCount > 0) {
            if (rightEdge) params.rightMargin = gap else params.leftMargin = gap
        }
        row.addView(bubble, if (rightEdge) 0 else -1, params)
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (returning) return true
        val action = event.actionMasked
        if (action == MotionEvent.ACTION_DOWN) {
            downX = event.x
            downY = event.y
            val bubble = bubbleAt(downX, downY) ?: return false
            candidate = bubble.takeIf { it.tag != null }
            trail.track(event)
            return super.dispatchTouchEvent(event)
        }
        val bubble = candidate ?: return super.dispatchTouchEvent(event)
        trail.track(event)
        if (trail.visibility != VISIBLE) {
            if (!shouldDrag(event)) return super.dispatchTouchEvent(event)
            val cancel = MotionEvent.obtain(event)
            cancel.action = MotionEvent.ACTION_CANCEL
            super.dispatchTouchEvent(cancel)
            cancel.recycle()
            startDrag(bubble)
        }
        val x = bubbleCenterX(bubble)
        val y = scroll.y + diameter / 2f
        trail.follow(x + event.x - downX, y + event.y - downY)
        if (action == MotionEvent.ACTION_MOVE) return true
        returning = true
        val id = bubble.tag as String
        val removed = trail.finish(event, x, y, x > width / 2) { remove ->
            endDrag()
            if (remove && id.isEmpty()) onClose(id)
        }
        if (removed && id.isNotEmpty()) onClose(id)
        return true
    }

    private fun bubbleCenterX(bubble: View) =
        scroll.x + row.x + bubble.x - scroll.scrollX + diameter / 2f

    private fun bubbleAt(x: Float, y: Float): View? {
        if (y < scroll.y || y >= scroll.y + diameter) return null
        if (x < scroll.left || x >= scroll.right) return null
        val local = x - scroll.left - row.left + scroll.scrollX
        for (index in 0 until row.childCount) {
            val bubble = row.getChildAt(index)
            if (local >= bubble.left && local < bubble.right) return bubble
        }
        return null
    }

    private fun shouldDrag(event: MotionEvent): Boolean {
        val dx = abs(event.x - downX)
        val dy = event.y - downY
        val moving = event.actionMasked == MotionEvent.ACTION_MOVE ||
            event.actionMasked == MotionEvent.ACTION_UP
        if (moving && abs(dy) > slop && abs(dy) > dx) return true
        if (!moving || dx > slop) {
            candidate = null
        }
        return false
    }

    private fun startDrag(bubble: View) {
        val visible = Rect()
        getWindowVisibleDisplayFrame(visible)
        val location = IntArray(2)
        getLocationOnScreen(location)
        val bottom = minOf(height, visible.bottom - location[1])
        val stack = bubble.tag == ""
        if (stack) {
            trail.faces(null, threads, unread)
        } else {
            trail.faces((bubble as Button).text.toString(), emptyList(), 0)
        }
        val x = bubbleCenterX(bubble)
        trail.place(x, scroll.y + diameter / 2f, x > width / 2)
        trail.begin(width, bottom)
        trail.visibility = VISIBLE
        scroll.visibility = INVISIBLE
        badge.visibility = INVISIBLE
        pointer.visibility = INVISIBLE
        onDrag(true)
    }

    private fun endDrag() {
        candidate = null
        if (trail.visibility != VISIBLE) return
        trail.reset()
        returning = false
        trail.visibility = INVISIBLE
        scroll.visibility = VISIBLE
        badge.visibility = if (unread > 0) VISIBLE else GONE
        pointer.visibility = VISIBLE
        onDrag(false)
    }

    override fun onDetachedFromWindow() {
        endDrag()
        super.onDetachedFromWindow()
    }

    private val panelColor get() = if (dark) 0xff1e1e2e.toInt() else 0xffeff1f5.toInt()
    private val accent get() = if (dark) 0xffcba6f7.toInt() else 0xff8839ef.toInt()

    private fun label(size: Float) = TextView(context).apply {
        setTextSize(TypedValue.COMPLEX_UNIT_DIP, size)
        setTextColor(Color.WHITE)
        gravity = Gravity.CENTER
        includeFontPadding = false
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }

    private fun circle(fill: Int, stroke: Int = 0, width: Int = 0) = GradientDrawable().apply {
        shape = GradientDrawable.OVAL
        setColor(fill)
        if (width > 0) setStroke(width, stroke)
    }

    private fun rounded(fill: Int, radius: Int) = GradientDrawable().apply {
        cornerRadius = radius.toFloat()
        setColor(fill)
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).roundToInt()
}
