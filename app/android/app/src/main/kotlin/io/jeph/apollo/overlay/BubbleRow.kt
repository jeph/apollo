package io.jeph.apollo.overlay

import android.animation.ValueAnimator
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.LayerDrawable
import android.graphics.drawable.RippleDrawable
import android.os.Build
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import androidx.appcompat.content.res.AppCompatResources
import androidx.core.view.isEmpty
import androidx.core.view.isNotEmpty
import io.jeph.apollo.R
import kotlin.math.roundToInt

internal fun View.bubblePixels(dp: Int) = (dp * resources.displayMetrics.density).roundToInt()

internal class BubbleRow(context: Context) : LinearLayout(context) {
    private var bindActions: ((View, String?) -> Unit)? = null
    var rightEdge = false
        private set
    val diameter = bubblePixels(BUBBLE_DIAMETER)
    val gap = bubblePixels(12)
    val edge = bubblePixels(16)
    private var threads = emptyList<BubbleFace>()
    private var dark = false
    val launcher: View get() = bubbleAtIndex(0)
    var active: View? = null
        private set

    init {
        isBaselineAligned = false
        layoutDirection = LAYOUT_DIRECTION_LTR
        clipChildren = false
        clipToPadding = false
        setPadding(edge, 0, edge, 0)
    }

    fun configure(rightEdge: Boolean, onSelect: (String?) -> Unit, onClose: (String) -> Unit) {
        this.rightEdge = rightEdge
        gravity = if (rightEdge) Gravity.END else Gravity.START
        bindActions = { bubble, id ->
            bubble.isFocusable = true
            bubble.setOnClickListener { onSelect(id) }
            if (id != null) {
                val action = if (id.isEmpty()) "Remove all bubbles" else "Remove bubble"
                bubble.enableDismissal(action) { onClose(id) }
            }
        }
    }

    fun needsRebuild(threads: List<BubbleFace>, dark: Boolean): Boolean {
        if (isEmpty() || this.dark != dark || this.threads.size != threads.size) return true
        return threads.indices.any { this.threads[it].id != threads[it].id }
    }

    fun rebuild(threads: List<BubbleFace>, dark: Boolean) {
        this.dark = dark
        this.threads = threads
        removeAllViews()
        addBubble(BubbleFace.LAUNCHER)
        for (thread in threads) addBubble(thread)
        addBubble(BubbleFace.NEW_CHAT)
    }

    fun update(threads: List<BubbleFace>) {
        threads.forEachIndexed { index, thread ->
            if (thread != this.threads[index]) bubbleAtIndex(index + 1).bind(thread)
        }
        this.threads = threads
    }

    fun select(id: String?) {
        val index = when (id) {
            null -> childCount - 1
            "" -> 0
            else -> threads.indexOfFirst { it.id == id } + 1
        }
        active?.isSelected = false
        active = bubbleAtIndex(index).apply { isSelected = true }
    }

    fun spread(progress: Float) {
        val front = active ?: return
        for (index in 0 until childCount) {
            val face = getChildAt(index)
            val behind = face !== front
            face.translationX = (front.left - face.left) * (1f - progress)
            face.translationZ = if (behind) 0f else 1f - progress
            face.alpha = if (behind) progress else 1f
        }
    }

    fun bubbleAt(localX: Float): View? {
        for (index in 0 until childCount) {
            val bubble = getChildAt(index)
            if (localX >= bubble.left && localX < bubble.right) return bubble
        }
        return null
    }

    fun populateTrail(trail: BubbleTrail, bubble: View, unread: Int) {
        if (bubble === launcher) {
            trail.faces(BubbleFace.LAUNCHER, dark, threads, unread)
        } else {
            trail.faces(threads.first { it.id == bubble.tag }, dark)
        }
    }

    private fun bubbleAtIndex(index: Int): BubbleButton =
        getChildAt(if (rightEdge) childCount - 1 - index else index) as BubbleButton

    private fun addBubble(model: BubbleFace) {
        val id = model.id
        val bubble = BubbleButton(context).apply {
            tag = id
            configure(dark, this@BubbleRow.rightEdge)
            bind(model)
            gravity = Gravity.CENTER
            includeFontPadding = false
            setTextSize(TypedValue.COMPLEX_UNIT_DIP, model.textSize)
            setTextColor(model.ink(dark))
            background = bubbleBackground(model)
        }
        bindActions?.invoke(bubble, id)
        val params = LayoutParams(diameter, diameter)
        if (isNotEmpty()) {
            if (rightEdge) params.marginEnd = gap else params.marginStart = gap
        }
        addView(bubble, if (rightEdge) 0 else -1, params)
    }

    private fun bubbleBackground(model: BubbleFace): RippleDrawable {
        val fill = model.fill(dark, context.getColor(R.color.launcher_background))
        val rim = if (dark) 0x2ecdd6f4 else 0x2e4c4f69
        val disc = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(fill)
            setStroke(bubblePixels(1), rim)
        }
        val face = if (model.id == "") {
            val logo = requireNotNull(
                AppCompatResources.getDrawable(context, R.drawable.ic_launcher_foreground)
            )
            LayerDrawable(arrayOf(disc, logo))
        } else {
            disc
        }
        return RippleDrawable(ColorStateList.valueOf(rim), face, null)
    }
}

private class BubbleButton(context: Context) : Button(context, null, 0) {
    private var rightEdge = false
    private val density = resources.displayMetrics.density
    private val indicator = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = badgeFill(false)
        strokeCap = Paint.Cap.ROUND
        strokeWidth = WORKING_STROKE * density
    }
    private val border = Paint(Paint.ANTI_ALIAS_FLAG)
    private val redraw = Runnable { invalidate() }
    private var status = BubbleStatus.IDLE

    fun configure(dark: Boolean, rightEdge: Boolean) {
        this.rightEdge = rightEdge
        border.color = if (dark) 0xff1e1e2e.toInt() else 0xff4c4f69.toInt()
    }

    fun bind(face: BubbleFace) {
        text = face.glyph
        status = face.status
        if (status != BubbleStatus.WORKING) removeCallbacks(redraw)
        contentDescription = when (status) {
            BubbleStatus.IDLE -> face.title
            BubbleStatus.WORKING -> "${face.title}, working"
            BubbleStatus.UNREAD -> "${face.title}, unread"
        }
        invalidate()
    }

    override fun onDetachedFromWindow() {
        removeCallbacks(redraw)
        super.onDetachedFromWindow()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        when (status) {
            BubbleStatus.IDLE -> return
            BubbleStatus.WORKING -> drawSpinner(canvas)
            BubbleStatus.UNREAD -> drawUnread(canvas)
        }
    }

    private fun drawSpinner(canvas: Canvas) {
        val inset = indicator.strokeWidth
        val angle = (drawingTime % WORKING_PERIOD_MS) * DEGREES_PER_MS
        indicator.style = Paint.Style.STROKE
        canvas.drawArc(
            inset,
            inset,
            width - inset,
            height - inset,
            angle,
            WORKING_SWEEP,
            false,
            indicator
        )
        if (!isAttachedToWindow || !isShown) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !ValueAnimator.areAnimatorsEnabled()
        ) {
            return
        }
        removeCallbacks(redraw)
        postDelayed(redraw, WORKING_FRAME_DELAY_MS)
    }

    private fun drawUnread(canvas: Canvas) {
        val inset = UNREAD_INSET * density
        val x = if (rightEdge) inset else width - inset
        indicator.style = Paint.Style.FILL
        canvas.drawCircle(x, inset, UNREAD_BORDER_RADIUS * density, border)
        canvas.drawCircle(x, inset, UNREAD_RADIUS * density, indicator)
    }
}

private const val WORKING_STROKE = 3f
private const val WORKING_PERIOD_MS = 1200L
private const val DEGREES_PER_MS = 360f / WORKING_PERIOD_MS
private const val WORKING_SWEEP = 110f
private const val WORKING_FRAME_DELAY_MS = 33L
private const val UNREAD_INSET = 9f
private const val UNREAD_BORDER_RADIUS = 8f
private const val UNREAD_RADIUS = 6f
