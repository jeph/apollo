package io.jeph.apollo.overlay

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.LayerDrawable
import android.graphics.drawable.RippleDrawable
import android.icu.text.BreakIterator
import android.os.Bundle
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.Button
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.abs
import kotlin.math.roundToInt

class BubbleStrip(
    context: Context,
    private val onSelect: (String?) -> Unit,
    private val onClose: (String) -> Unit,
    private val onDrag: (Boolean) -> Unit,
) : FrameLayout(context) {
    private val diameter = dp(56)
    private val gap = dp(12)
    private val edge = dp(16)
    private val slop = ViewConfiguration.get(context).scaledTouchSlop
    private val characters = BreakIterator.getCharacterInstance()
    private val row = LinearLayout(context).apply {
        clipChildren = false
        clipToPadding = false
        setPadding(edge, 0, edge, 0)
    }
    private val scroll = HorizontalScrollView(context).apply {
        clipChildren = false
        isHorizontalScrollBarEnabled = false
        addView(row, LayoutParams(LayoutParams.WRAP_CONTENT, diameter))
        setOnScrollChangeListener { _, _, _, _, _ -> alignIndicators() }
    }
    private val pointer = View(context).apply { rotation = 45f }
    private val badge = label(12.5f).apply {
        setTypeface(null, Typeface.BOLD)
        minWidth = dp(24)
        setPadding(dp(7), 0, dp(7), 0)
    }
    private val target = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
        visibility = INVISIBLE
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        addView(label(32f).apply {
            text = "×"
            background = circle(0x660a080e, Color.WHITE, dp(2))
        }, dp(72), dp(72))
        addView(label(13f).apply {
            text = "Release to close"
            setPadding(dp(10), dp(4), dp(10), dp(4))
            background = rounded(0x990a080e.toInt(), dp(14))
        }, LinearLayout.LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
            topMargin = dp(10)
        })
    }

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
        addView(target, LayoutParams(
            LayoutParams.WRAP_CONTENT,
            LayoutParams.WRAP_CONTENT,
            Gravity.TOP or Gravity.CENTER_HORIZONTAL,
        ))
        addView(scroll, LayoutParams(LayoutParams.WRAP_CONTENT, diameter))
        addView(pointer, edge, edge)
        addView(badge, LayoutParams.WRAP_CONTENT, dp(24))
    }

    fun render(threads: List<BubbleThread>, selected: String?, unread: Int, dark: Boolean) {
        val rebuild = row.childCount == 0 || this.dark != dark || this.threads != threads
        if (rebuild) {
            endDrag()
            this.dark = dark
            this.threads = threads
            row.removeAllViews()
            addBubble("", "Apollo", "")
            for (thread in threads) {
                val title = thread.title.trim().ifEmpty { "Conversation" }
                characters.setText(title)
                addBubble(thread.id, title, title.substring(0, characters.next()).uppercase())
            }
            addBubble(null, "New conversation", "+")
            pointer.background = rounded(panelColor, dp(3))
            badge.background = rounded(accent, dp(12))
            badge.setTextColor(if (dark) 0xff11111b.toInt() else Color.WHITE)
        }
        if (rebuild || this.unread != unread) {
            this.unread = unread
            badge.visibility = if (unread > 0) VISIBLE else GONE
            badge.text = if (unread > 99) "99+" else unread.toString()
            row.getChildAt(0).contentDescription = if (unread > 0) {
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
        this.selected = row.getChildAt(index).apply { isSelected = true }
        revealSelection = true
        requestLayout()
    }

    fun position(panelTop: Int) {
        scroll.y = (panelTop - gap - diameter).toFloat()
        badge.y = scroll.y - dp(4)
        pointer.y = panelTop - edge / 2f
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

    private fun alignIndicators() {
        val active = selected ?: return
        val start = scroll.left + row.left - scroll.scrollX
        pointer.x = start + active.left + (diameter - edge) / 2f
        badge.x = (start + row.getChildAt(0).right + dp(4) - badge.width).toFloat()
    }

    private fun addBubble(id: String?, description: String, glyph: String) {
        val fill = when (id) {
            "" -> panelColor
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
            val halo = circle(if (dark) 0xff26273a.toInt() else 0xffe6e9ef.toInt())
            LayerDrawable(arrayOf(disc, halo, circle(accent))).apply {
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
            if (!id.isNullOrEmpty()) {
                setAccessibilityDelegate(closeAction)
                setOnKeyListener(closeOnDelete(id))
            }
        }
        row.addView(bubble, LinearLayout.LayoutParams(diameter, diameter).apply {
            if (row.childCount > 0) marginStart = gap
        })
    }

    private fun closeOnDelete(id: String) = OnKeyListener { _, key, event ->
        if (key != KeyEvent.KEYCODE_DEL && key != KeyEvent.KEYCODE_FORWARD_DEL) {
            return@OnKeyListener false
        }
        if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) onClose(id)
        true
    }
    private val closeAction = object : AccessibilityDelegate() {
        override fun onInitializeAccessibilityNodeInfo(host: View, info: AccessibilityNodeInfo) {
            super.onInitializeAccessibilityNodeInfo(host, info)
            info.isDismissable = true
            info.addAction(AccessibilityNodeInfo.AccessibilityAction(
                AccessibilityNodeInfo.ACTION_DISMISS,
                "Close bubble",
            ))
        }

        override fun performAccessibilityAction(host: View, action: Int, args: Bundle?): Boolean {
            if (action != AccessibilityNodeInfo.ACTION_DISMISS) {
                return super.performAccessibilityAction(host, action, args)
            }
            onClose(host.tag as String)
            return true
        }
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        val action = event.actionMasked
        if (action == MotionEvent.ACTION_DOWN) {
            downX = event.x
            downY = event.y
            val bubble = bubbleAt(downX, downY) ?: return false
            candidate = bubble.takeUnless { (it.tag as String?).isNullOrEmpty() }
            return super.dispatchTouchEvent(event)
        }
        val bubble = candidate ?: return super.dispatchTouchEvent(event)
        if (target.visibility != VISIBLE) {
            if (!shouldDrag(event)) return super.dispatchTouchEvent(event)
            val cancel = MotionEvent.obtain(event)
            cancel.action = MotionEvent.ACTION_CANCEL
            super.dispatchTouchEvent(cancel)
            cancel.recycle()
            startDrag(bubble)
        }
        if (action == MotionEvent.ACTION_MOVE) {
            moveDrag(bubble, event.x, event.y)
            return true
        }
        val close = action == MotionEvent.ACTION_UP && moveDrag(bubble, event.x, event.y)
        endDrag()
        if (close) onClose(bubble.tag as String)
        return true
    }

    private fun bubbleAt(x: Float, y: Float): View? {
        if (y < scroll.y || y >= scroll.y + diameter) return null
        val local = x - scroll.left - row.left + scroll.scrollX
        val slot = ((local - edge) / (diameter + gap)).toInt()
        val index = if (row.layoutDirection == LAYOUT_DIRECTION_RTL) {
            row.childCount - 1 - slot
        } else {
            slot
        }
        val bubble = row.getChildAt(index) ?: return null
        return bubble.takeIf { local >= it.left && local < it.right }
    }

    private fun shouldDrag(event: MotionEvent): Boolean {
        val dx = abs(event.x - downX)
        val dy = event.y - downY
        if (event.actionMasked == MotionEvent.ACTION_MOVE && dy > slop && dy > dx) return true
        if (event.actionMasked != MotionEvent.ACTION_MOVE || dx > slop || dy < -slop) {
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
        target.y = (bottom - dp(66) - target.getChildAt(0).height).toFloat()
        setBackgroundColor(0x770a080e)
        onDrag(true)
        target.visibility = VISIBLE
        setOtherBubblesVisible(bubble, false)
        bubble.translationZ = dp(8).toFloat()
        bubble.scaleX = 1.08f
        bubble.scaleY = 1.08f
    }

    private fun moveDrag(bubble: View, x: Float, y: Float): Boolean {
        bubble.x = x - scroll.left - row.left + scroll.scrollX - diameter / 2f
        bubble.y = y - scroll.y - diameter / 2f
        val radius = target.getChildAt(0).height / 2f
        val dx = x - width / 2f
        val dy = y - target.y - radius
        val hit = dx * dx + dy * dy <= radius * radius
        if (hit && !target.isActivated) performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
        target.isActivated = hit
        target.alpha = if (hit) 1f else 0.8f
        return hit
    }

    private fun endDrag() {
        val bubble = candidate ?: return
        candidate = null
        if (target.visibility != VISIBLE) return
        bubble.translationX = 0f
        bubble.translationY = 0f
        bubble.translationZ = 0f
        bubble.scaleX = 1f
        bubble.scaleY = 1f
        target.isActivated = false
        target.visibility = INVISIBLE
        setBackgroundColor(Color.TRANSPARENT)
        onDrag(false)
        setOtherBubblesVisible(bubble, true)
    }

    private fun setOtherBubblesVisible(dragged: View, visible: Boolean) {
        val state = if (visible) VISIBLE else INVISIBLE
        pointer.visibility = state
        if (unread > 0) badge.visibility = state
        for (index in 0 until row.childCount) {
            val bubble = row.getChildAt(index)
            if (bubble !== dragged) bubble.visibility = state
        }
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
