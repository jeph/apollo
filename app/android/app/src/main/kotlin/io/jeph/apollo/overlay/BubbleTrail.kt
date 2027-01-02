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
import android.view.animation.LinearInterpolator
import androidx.appcompat.content.res.AppCompatResources
import androidx.core.animation.doOnEnd
import androidx.core.graphics.ColorUtils
import androidx.core.graphics.withTranslation
import io.jeph.apollo.R
import io.jeph.apollo.assistant.orb.MILLIS_PER_SECOND
import kotlin.math.abs
import kotlin.math.exp

/** The first frame of a flight comes without any time since the last one. */
private const val MIN_FRAME_MS = 8L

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
    private lateinit var velocity: VelocityTracker
    private val painter = TrailPainter()
    protected var drawLeader = { canvas: Canvas -> painter.drawFace(canvas, 0f, 0f, leader) }
    private val spinner = BubbleSpinner(this, 1f)
    protected val frames get() = spinner.frames
    val touch = DragTouch()
    private var followers = emptyList<Follower>()
    private var leader = BubbleFace.LAUNCHER
    private var dark = false
    private var badge = ""
    val drag = BubbleDrag(touch)
    val centerX get() = drag.centerX
    val centerY get() = drag.centerY
    private var onRight = true
    private var lastFrame = 0L
    protected val size get() = drag.size
    private val departure = Departure()
    protected val hasFollowers get() = followers.isNotEmpty()

    /** The chats behind the front one haven't caught up with it yet. */
    protected var trailing = false
        private set
    private var purpose = DropPurpose.REMOVE

    /** The screen is dimmed around the X. */
    protected val dimsScreen get() = drag.reveal > 0f
    private val slide = ValueAnimator.ofFloat(0f, 1f).apply {
        duration = TARGET_REVEAL_MS
        interpolator = LinearInterpolator()
        addUpdateListener {
            drag.revealTarget(it.animatedFraction)
            invalidate()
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
        drag.moveTo(x / density, y / density)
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
        drag.aim(middle, bottom)
        this.purpose = purpose
        lastFrame = 0
        frames.hurried = true
        invalidate()
    }

    fun follow(x: Float, y: Float) {
        drag.follow(x, y)
        invalidate()
    }

    /** The bubble goes on its [flight] to this side of the screen, or into the X without one. */
    fun finish(flight: Flight?, right: Boolean, done: () -> Unit) {
        slide.cancel()
        onRight = right
        if (flight == null) departure.sink(done) else departure.fly(flight, done)
    }

    protected open fun glide(flight: Flight) {
        drag.moveTo(flight.x.position, flight.y.position)
        invalidate()
    }

    fun reset() {
        drag.hold.cancel()
        slide.cancel()
        departure.stop()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        canvas.scale(density, density)
        val now = drawingTime
        val dt = if (lastFrame == 0L) {
            0f
        } else {
            (now - lastFrame).coerceAtMost(MAX_FRAME_MS) / MILLIS_PER_SECOND
        }
        lastFrame = now
        if (dimsScreen) painter.drawTarget(canvas)
        trailing = false
        for (i in followers.indices.reversed()) {
            val face = followers[i]
            val destinationX = centerX + stackOffset(i, onRight)
            if (face.step(destinationX, centerY, dt)) trailing = true
            val x = face.x + drag.gather * (destinationX - face.x)
            val y = face.y + drag.gather * (centerY - face.y)
            painter.drawFace(canvas, x, y, face.model)
        }
        canvas.withTranslation(centerX, centerY) { drawLeader(this) }
        if (trailing) postInvalidateOnAnimation()
    }

    /** What the bubble does after it was let go. */
    private inner class Departure {
        private var animation: Animator? = null

        fun sink(done: () -> Unit) {
            animation = ValueAnimator.ofFloat(0f, 1f).apply {
                duration = drag.startSinking()
                interpolator = LinearInterpolator()
                addUpdateListener {
                    drag.sink(it.animatedFraction)
                    invalidate()
                }
                doOnEnd { end(done) }
                start()
            }
        }

        fun fly(flight: Flight, done: () -> Unit) {
            if (!ValueAnimator.areAnimatorsEnabled()) return end(done)
            frames.hurried = true
            drag.flight = flight
            val clock = TimeAnimator()
            clock.setTimeListener { _, _, elapsed ->
                drag.advance(elapsed.coerceAtLeast(MIN_FRAME_MS) / MILLIS_PER_SECOND)
                glide(flight)
                if (flight.hasLanded && !trailing) end(done)
            }
            // The first call comes from start() itself and can already end the flight.
            animation = clock
            clock.start()
        }

        private fun end(done: () -> Unit) {
            stop()
            done()
        }

        fun stop() {
            animation?.removeAllListeners()
            animation?.cancel()
            animation = null
            frames.hurried = false
            drag.stop()
        }
    }

    inner class DragTouch : DragSurface {
        override val density get() = this@BubbleTrail.density
        override val slop = ViewConfiguration.get(context).scaledTouchSlop

        /** In pixels per second, when the finger was lifted. */
        var speedX = 0f
            private set
        var speedY = 0f
            private set
        private val onHeld = Runnable {
            onHold()
            slide.start()
        }
        private var onHold = {}

        fun track(event: MotionEvent) {
            if (event.actionMasked == MotionEvent.ACTION_DOWN) velocity.clear()
            val dx = event.rawX - event.x
            val dy = event.rawY - event.y
            event.offsetLocation(dx, dy)
            velocity.addMovement(event)
            event.offsetLocation(-dx, -dy)
            if (event.actionMasked == MotionEvent.ACTION_UP) {
                velocity.computeCurrentVelocity(MILLIS_PER_SECOND.toInt())
                speedX = velocity.xVelocity
                speedY = velocity.yVelocity
            }
        }

        /** Starts a drag with [onHold] when the finger stays still, and shows the X. */
        fun whenHeld(onHold: () -> Unit) {
            this.onHold = onHold
        }

        override fun startHoldTimer(millis: Long) {
            stopHoldTimer()
            postDelayed(onHeld, millis)
        }

        override fun stopHoldTimer() {
            removeCallbacks(onHeld)
        }

        override fun captured() {
            performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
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
            val alpha = (Color.alpha(SCRIM_COLOR) * drag.reveal).toInt()
            canvas.drawColor(ColorUtils.setAlphaComponent(SCRIM_COLOR, alpha))
            val hiddenY = height / density + radius + TARGET_HIDDEN_MARGIN
            val y = drag.targetY + (hiddenY - drag.targetY) * (1f - drag.reveal)
            canvas.withTranslation(drag.targetX, y) {
                val targetRadius = if (drag.isCaptured) radius + TARGET_GROWTH else radius
                fill.color = if (drag.isCaptured) TARGET_HIT_COLOR else TARGET_COLOR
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
            val label = if (drag.isCaptured) purpose.release else purpose.hint
            if (text.measureText(label) + HINT_WIDTH_ALLOWANCE > drag.targetX * 2) {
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
