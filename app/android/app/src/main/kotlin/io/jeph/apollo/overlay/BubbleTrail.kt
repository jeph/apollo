package io.jeph.apollo.overlay

import android.animation.Animator
import android.animation.TimeAnimator
import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.VelocityTracker
import android.view.View
import android.view.ViewConfiguration
import android.view.animation.DecelerateInterpolator
import androidx.appcompat.content.res.AppCompatResources
import androidx.core.animation.doOnEnd
import androidx.core.graphics.ColorUtils
import androidx.core.graphics.withTranslation
import io.jeph.apollo.R
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.hypot

private const val HOLD_DELAY_MS = 100L
private const val MILLIS_PER_SECOND = 1_000
private const val MIN_FRAME_MS = 8L
private const val MAX_FRAME_MS = 64L
private const val TARGET_REVEAL_MS = 150L
private const val TARGET_HIDE_SECONDS = 0.15f
private const val MIN_SINK_MS = 90L
private const val MAX_SINK_MS = 260L
private const val TARGET_ACTIVE_FRACTION = 0.9f
private const val TARGET_BOTTOM_INSET = 100f
private const val TARGET_CAPTURE_RADIUS = 54f
private const val TARGET_RELEASE_RADIUS = 68f
private const val MIN_FLING_DISTANCE = 48
private const val MIN_FLING_SPEED = 1_200

/** The deceleration starts at twice the average speed, so the bubble keeps the one it was let go with. */
private fun sinkMillis(distance: Float, speed: Float) =
    (2 * MILLIS_PER_SECOND * distance / speed.coerceAtLeast(1f)).toLong()
        .coerceIn(MIN_SINK_MS, MAX_SINK_MS)

internal enum class DropPurpose(val hint: String, val release: String) {
    REMOVE_ALL("Drop here or flick down to remove all bubbles", "Release to remove"),
    REMOVE("Drop here or flick down to remove bubble", "Release to remove"),
    HANG_UP("Drop here or flick down to hang up", "Release to hang up");

    companion object {
        fun removing(all: Boolean) = if (all) REMOVE_ALL else REMOVE
    }
}

internal open class BubbleTrail(context: Context) : View(context) {
    protected val density get() = resources.displayMetrics.density
    protected lateinit var velocity: VelocityTracker
        private set
    private val painter = TrailPainter()
    protected var drawLeader = { canvas: Canvas -> painter.drawFace(canvas, 0f, 0f, leader) }
    private val spinner = BubbleSpinner(this, 1f)
    protected val frames get() = spinner.frames
    val touch = DragTouch()
    private var followers = emptyList<Follower>()
    private var leader = BubbleFace.LAUNCHER
    private var dark = false
    private var badge = ""
    var centerX = 0f
        protected set
    var centerY = 0f
        protected set
    private var targetX = 0f
    private var targetY = 0f
    private var hit = false
    private var dragging = false
    private var onRight = true
    private var lastFrame = 0L
    protected var size = 1f
        private set
    private var gather = 0f
    private val departure = Departure()
    protected val flying get() = departure.isFlight
    protected val hasFollowers get() = followers.isNotEmpty()

    /** The chats behind the front one haven't caught up with it yet. */
    protected var trailing = false
        private set
    private var purpose = DropPurpose.REMOVE
    private var reveal = 0f

    /** The screen is dimmed around the X. */
    protected val dimsScreen get() = reveal > 0f
    private val targetActive get() = reveal >= TARGET_ACTIVE_FRACTION
    private val slide = ValueAnimator.ofFloat(0f, 1f).apply {
        duration = TARGET_REVEAL_MS
        interpolator = DecelerateInterpolator()
        addUpdateListener {
            reveal = it.animatedFraction
            if (reveal == 1f) follow(centerX * density, centerY * density) else invalidate()
        }
    }

    fun faces(
        front: BubbleFace,
        dark: Boolean,
        unread: Int = 0,
        trailing: Sequence<BubbleFace> = emptySequence()
    ) {
        leader = front
        if (front.id == null) painter.compose.setTint(front.ink(dark))
        if (front.status != BubbleStatus.WORKING) spinner.stop()
        this.dark = dark
        followers = trailing.mapIndexed(::Follower).toList()
        badge = if (unread > 0) badgeText(unread) else ""
        invalidate()
    }

    fun place(x: Float, y: Float, right: Boolean) {
        onRight = right
        centerX = x / density
        centerY = y / density
        followers.forEachIndexed { i, face ->
            face.reset(centerX + stackOffset(i, onRight), centerY)
        }
        invalidate()
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        velocity = VelocityTracker.obtain()
    }

    override fun onVisibilityAggregated(isVisible: Boolean) {
        super.onVisibilityAggregated(isVisible)
        if (isVisible) invalidate() else spinner.stop()
    }

    override fun onDetachedFromWindow() {
        reset()
        velocity.recycle()
        super.onDetachedFromWindow()
    }

    /** The X appears in the [middle], some way above the [bottom]. */
    fun begin(middle: Float, bottom: Float, purpose: DropPurpose) {
        dragging = true
        targetX = middle / density
        targetY = bottom / density - TARGET_BOTTOM_INSET
        this.purpose = purpose
        lastFrame = 0
        frames.hurried = true
        invalidate()
    }

    fun follow(x: Float, y: Float) {
        val dx = x / density - targetX
        val dy = y / density - targetY
        val radius = if (hit) TARGET_RELEASE_RADIUS else TARGET_CAPTURE_RADIUS
        val inside = targetActive && dx * dx + dy * dy <= radius * radius
        if (inside && !hit) performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
        hit = inside
        centerX = if (hit) targetX else x / density
        centerY = if (hit) targetY else y / density
        invalidate()
    }

    /** Returns whether the bubble goes into the X instead of on its [flight]. */
    fun finish(
        event: MotionEvent,
        right: Boolean,
        done: (Boolean) -> Unit,
        flight: () -> Flight
    ): Boolean {
        slide.cancel()
        val fling = event.rawY - touch.y > MIN_FLING_DISTANCE * density &&
            velocity.yVelocity > MIN_FLING_SPEED * density &&
            velocity.yVelocity > abs(velocity.xVelocity)
        val remove = event.actionMasked == MotionEvent.ACTION_UP && targetActive && (hit || fling)
        hit = hit && remove
        onRight = right
        dragging = false
        if (remove) departure.sink(done) else departure.fly(flight(), done)
        return remove
    }

    protected open fun glide(flight: Flight) {
        centerX = flight.x.position
        centerY = flight.y.position
        invalidate()
    }

    fun reset() {
        touch.cancel()
        slide.cancel()
        departure.stop()
        dragging = false
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        canvas.scale(density, density)
        val now = drawingTime
        val dt = if (lastFrame == 0L) {
            0f
        } else {
            (now - lastFrame).coerceAtMost(MAX_FRAME_MS) / MILLIS_PER_SECOND.toFloat()
        }
        lastFrame = now
        if (dimsScreen) painter.drawTarget(canvas)
        trailing = false
        for (i in followers.indices.reversed()) {
            val face = followers[i]
            val destinationX = centerX + stackOffset(i, onRight)
            if (face.step(destinationX, centerY, dt)) trailing = true
            val x = face.x + gather * (destinationX - face.x)
            val y = face.y + gather * (centerY - face.y)
            painter.drawFace(canvas, x, y, face.model)
        }
        canvas.withTranslation(centerX, centerY) { drawLeader(this) }
        if (trailing) postInvalidateOnAnimation()
    }

    /** What the bubble does after it was let go. */
    private inner class Departure {
        private var animation: Animator? = null

        /** Not while it goes into the X, which nothing can stop. */
        val isFlight get() = animation is TimeAnimator

        fun sink(done: (Boolean) -> Unit) {
            val fromX = centerX
            val fromY = centerY
            val dx = targetX - fromX
            val dy = targetY - fromY
            val initialReveal = reveal
            animation = ValueAnimator.ofFloat(0f, 1f).apply {
                duration = sinkMillis(hypot(dx, dy), velocity.yVelocity / density)
                interpolator = DecelerateInterpolator()
                addUpdateListener {
                    val t = it.animatedFraction
                    gather = t * t
                    centerX = fromX + dx * t
                    centerY = fromY + dy * t
                    reveal = initialReveal * (1f - t)
                    size = 1f - t * t
                    invalidate()
                }
                doOnEnd { end(removed = true, done) }
                start()
            }
        }

        fun fly(flight: Flight, done: (Boolean) -> Unit) {
            if (!ValueAnimator.areAnimatorsEnabled()) return end(removed = false, done)
            frames.hurried = true
            val clock = TimeAnimator()
            clock.setTimeListener { _, _, elapsed ->
                val time = elapsed.coerceIn(MIN_FRAME_MS, MAX_FRAME_MS)
                val seconds = time / MILLIS_PER_SECOND.toFloat()
                flight.advance(seconds)
                reveal = (reveal - seconds / TARGET_HIDE_SECONDS).coerceAtLeast(0f)
                glide(flight)
                if (flight.hasLanded && !trailing) end(removed = false, done)
            }
            // The first call comes from start() itself and can already end the flight.
            animation = clock
            clock.start()
        }

        private fun end(removed: Boolean, done: (Boolean) -> Unit) {
            stop()
            done(removed)
        }

        fun stop() {
            animation?.removeAllListeners()
            animation?.cancel()
            animation = null
            frames.hurried = false
            gather = 0f
            reveal = 0f
            hit = false
            size = 1f
        }
    }

    inner class DragTouch {
        private val slop = ViewConfiguration.get(context).scaledTouchSlop
        private var pending: Runnable? = null
        private var x = 0f
        var y = 0f
            private set

        fun track(event: MotionEvent) {
            if (event.actionMasked == MotionEvent.ACTION_DOWN) velocity.clear()
            update(event)
            val dx = event.rawX - event.x
            val dy = event.rawY - event.y
            event.offsetLocation(dx, dy)
            velocity.addMovement(event)
            event.offsetLocation(-dx, -dy)
            if (event.actionMasked == MotionEvent.ACTION_UP) {
                velocity.computeCurrentVelocity(MILLIS_PER_SECOND)
            }
        }

        /** The bubble was let go at [x] and [y], in dp. A cancelled drag has no speed. */
        fun release(event: MotionEvent, x: Float, y: Float): Release {
            val isThrown = event.actionMasked == MotionEvent.ACTION_UP
            return Release(
                x,
                y,
                if (isThrown) velocity.xVelocity / density else 0f,
                if (isThrown) velocity.yVelocity / density else 0f
            )
        }

        fun awaitHold(event: MotionEvent, startDrag: () -> Unit) {
            cancel()
            val callback = Runnable {
                pending = null
                startDrag()
                slide.start()
            }
            schedule(event, callback)
        }

        private fun update(event: MotionEvent) {
            val callback = pending ?: return
            val moved = exceedsSlop(event.rawX - x, event.rawY - y, slop)
            val moves = event.actionMasked == MotionEvent.ACTION_MOVE
            if (moves && !moved) return
            cancel()
            if (moves) schedule(event, callback)
        }

        fun cancel() {
            pending?.let { removeCallbacks(it) }
            pending = null
        }

        private fun schedule(event: MotionEvent, callback: Runnable) {
            pending = callback
            x = event.rawX
            y = event.rawY
            postDelayed(callback, HOLD_DELAY_MS)
        }
    }

    private inner class TrailPainter {
        private val launcherFill = context.getColor(R.color.launcher_background)
        private val logo = requireNotNull(
            AppCompatResources.getDrawable(context, R.drawable.ic_launcher_foreground)
        ).apply {
            setBounds(-BUBBLE_RADIUS, -BUBBLE_RADIUS, BUBBLE_RADIUS, BUBBLE_RADIUS)
        }
        val compose = requireNotNull(
            AppCompatResources.getDrawable(context, R.drawable.ic_new_conversation)
        ).mutate().apply {
            setBounds(-BUBBLE_RADIUS, -BUBBLE_RADIUS, BUBBLE_RADIUS, BUBBLE_RADIUS)
        }
        private val radius = BUBBLE_RADIUS.toFloat()
        private val disc = Paint(Paint.ANTI_ALIAS_FLAG)
        private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
        private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.DEFAULT_BOLD
            textAlign = Paint.Align.CENTER
        }
        private val glyphPainter = GlyphPainter(BubbleFace.GLYPH_SIZE)
        private val rim = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1f
            color = 0x40CDD6F4
        }

        fun drawFace(canvas: Canvas, x: Float, y: Float, face: BubbleFace) {
            canvas.withTranslation(x, y) {
                scale(size, size)
                disc.color = face.fill(dark, launcherFill)
                drawCircle(0f, 0f, radius, disc)
                drawCircle(0f, 0f, radius, rim)
                drawContent(this, face)
                if (face !== leader) return@withTranslation
                if (face.status == BubbleStatus.WORKING) spinner.draw(this, 0f, 0f, radius)
                if (badge.isNotEmpty()) drawBadge(this)
            }
        }

        private fun drawContent(canvas: Canvas, face: BubbleFace) {
            when (face.id) {
                "" -> logo.draw(canvas)
                null -> compose.draw(canvas)
                else -> glyphPainter.draw(canvas, face.glyph, face.ink(dark), 0f, 0f)
            }
        }

        private fun drawBadge(canvas: Canvas) {
            fill.color = badgeFill(dark)
            text.color = badgeInk(dark)
            text.textSize = BADGE_TEXT_SIZE
            val width = maxOf(BADGE_HEIGHT.toFloat(), text.measureText(badge) + 2 * BADGE_PADDING)
            val top = -radius - BADGE_OVERHANG
            val left = if (onRight) top else -top - width
            val corner = BADGE_RADIUS.toFloat()
            canvas.drawRoundRect(left, top, left + width, top + BADGE_HEIGHT, corner, corner, fill)
            val baseline = top + corner - (text.ascent() + text.descent()) / 2
            canvas.drawText(badge, left + width / 2, baseline, text)
        }

        fun drawTarget(canvas: Canvas) {
            val alpha = (Color.alpha(SCRIM_COLOR) * reveal).toInt()
            canvas.drawColor(ColorUtils.setAlphaComponent(SCRIM_COLOR, alpha))
            val hiddenY = height / density + radius + TARGET_HIDDEN_MARGIN
            canvas.withTranslation(targetX, targetY + (hiddenY - targetY) * (1f - reveal)) {
                val targetRadius = if (hit) radius + TARGET_GROWTH else radius
                fill.color = if (hit) TARGET_HIT_COLOR else TARGET_COLOR
                drawCircle(0f, 0f, targetRadius, fill)
                fill.color = Color.WHITE
                fill.style = Paint.Style.STROKE
                fill.strokeWidth = 2f
                drawCircle(0f, 0f, targetRadius, fill)
                fill.strokeWidth = CROSS_STROKE_WIDTH
                val arm = CROSS_HALF_SIZE
                drawLine(-arm, -arm, arm, arm, fill)
                drawLine(-arm, arm, arm, -arm, fill)
                fill.style = Paint.Style.FILL
                drawHint(this)
            }
        }

        private fun drawHint(canvas: Canvas) {
            fill.color = HINT_COLOR
            text.color = Color.WHITE
            text.textSize = HINT_TEXT_SIZE
            val label = if (hit) purpose.release else purpose.hint
            if (text.measureText(label) + HINT_WIDTH_ALLOWANCE > targetX * 2) {
                text.textSize = COMPACT_HINT_TEXT_SIZE
            }
            val half = text.measureText(label) / 2 + HINT_PADDING
            canvas.drawRoundRect(
                -half,
                HINT_CENTER_Y - HINT_RADIUS,
                half,
                HINT_CENTER_Y + HINT_RADIUS,
                HINT_RADIUS,
                HINT_RADIUS,
                fill
            )
            val baseline = HINT_CENTER_Y - (text.ascent() + text.descent()) / 2
            canvas.drawText(label, 0f, baseline, text)
        }
    }
}

private const val SCRIM_COLOR = 0x550A080E
private const val TARGET_HIDDEN_MARGIN = 5f
private const val TARGET_GROWTH = 4f
private const val TARGET_HIT_COLOR = 0xfff38ba8.toInt()
private const val TARGET_COLOR = 0xdd1e1e2e.toInt()
private const val CROSS_STROKE_WIDTH = 3f
private const val CROSS_HALF_SIZE = 10f
private const val HINT_COLOR = 0xee1e1e2e.toInt()
private const val HINT_TEXT_SIZE = 13f
private const val COMPACT_HINT_TEXT_SIZE = 11f
private const val HINT_WIDTH_ALLOWANCE = 32f
private const val HINT_PADDING = 12f
private const val HINT_CENTER_Y = 70f
private const val HINT_RADIUS = 15f

private const val FOLLOWER_FREQUENCY = 37f
private const val FOLLOWER_LAG = 0.55f
private const val SETTLE_DISTANCE = 0.2f
private const val SETTLE_SPEED = 2f

private class Follower(index: Int, val model: BubbleFace) {
    private val frequency = FOLLOWER_FREQUENCY / (1f + index * FOLLOWER_LAG)
    var x = 0f
    var y = 0f
    private var vx = 0f
    private var vy = 0f

    fun reset(x: Float, y: Float) {
        this.x = x
        this.y = y
        vx = 0f
        vy = 0f
    }

    fun step(targetX: Float, targetY: Float, dt: Float): Boolean {
        val dx = x - targetX
        val dy = y - targetY
        if (abs(dx) + abs(dy) < SETTLE_DISTANCE && abs(vx) + abs(vy) < SETTLE_SPEED) {
            reset(targetX, targetY)
            return false
        }
        val decay = exp(-frequency * dt)
        val ax = (vx + frequency * dx) * dt
        val ay = (vy + frequency * dy) * dt
        x = targetX + (dx + ax) * decay
        y = targetY + (dy + ay) * decay
        vx = (vx - frequency * ax) * decay
        vy = (vy - frequency * ay) * decay
        return true
    }
}
