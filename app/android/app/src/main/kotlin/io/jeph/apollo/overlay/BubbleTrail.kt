package io.jeph.apollo.overlay

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.Shader
import android.graphics.Typeface
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.VelocityTracker
import android.view.View
import android.view.animation.LinearInterpolator
import io.jeph.apollo.R
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.hypot

internal open class BubbleTrail(context: Context) : View(context) {
    protected val density get() = resources.displayMetrics.density
    private val launcherFill = context.getColor(R.color.launcher_background)
    private val logo = requireNotNull(context.getDrawable(R.drawable.ic_launcher_foreground)).apply {
        setBounds(-BUBBLE_RADIUS, -BUBBLE_RADIUS, BUBBLE_RADIUS, BUBBLE_RADIUS)
    }
    private val radius = BUBBLE_RADIUS.toFloat()
    private val shadow = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        shader = RadialGradient(
            0f, 2f, radius + 8f,
            intArrayOf(0x48000000, 0x40000000, Color.TRANSPARENT),
            floatArrayOf(0f, 0.7f, 1f),
            Shader.TileMode.CLAMP,
        )
    }
    private val disc = Paint(Paint.ANTI_ALIAS_FLAG)
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = Typeface.DEFAULT_BOLD
        textAlign = Paint.Align.CENTER
    }
    private val rim = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 1f
        color = 0x40CDD6F4
    }
    protected lateinit var velocity: VelocityTracker
        private set
    private var followers = emptyList<Follower>()
    private var leader = BubbleFace.LAUNCHER
    private var dark = false
    private var wholeStack = false
    private var badge = ""
    private var centerX = 0f
    private var centerY = 0f
    private var targetX = 0f
    private var targetY = 0f
    private var hit = false
    private var dragging = false
    private var onRight = true
    private var lastFrame = 0L
    private var size = 1f
    private var gather = 0f
    private var release: ValueAnimator? = null
    private var startY = 0f
    private var hint = ""

    private var dim = 0f

    fun faces(
        front: BubbleFace,
        dark: Boolean,
        threads: List<BubbleFace>? = null,
        unread: Int = 0,
    ) {
        leader = front
        this.dark = dark
        wholeStack = threads != null
        followers = threads.orEmpty().asSequence()
            .filter { it.id != front.id }
            .take(2)
            .map(::Follower)
            .toList()
        badge = when {
            unread <= 0 -> ""
            unread > 99 -> "99+"
            else -> unread.toString()
        }
        invalidate()
    }

    fun place(x: Float, y: Float, right: Boolean) {
        onRight = right
        centerX = x / density
        centerY = y / density
        followers.forEachIndexed { i, face -> face.reset(centerX + offset(i), centerY) }
        invalidate()
    }

    private fun offset(index: Int) = stackOffset(index, onRight)

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        velocity = VelocityTracker.obtain()
    }

    override fun onDetachedFromWindow() {
        velocity.recycle()
        super.onDetachedFromWindow()
    }

    fun track(event: MotionEvent) {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) {
            velocity.clear()
            startY = event.rawY
        }
        val dx = event.rawX - event.x
        val dy = event.rawY - event.y
        event.offsetLocation(dx, dy)
        velocity.addMovement(event)
        event.offsetLocation(-dx, -dy)
        if (event.actionMasked == MotionEvent.ACTION_UP) velocity.computeCurrentVelocity(1000)
    }

    fun begin(width: Int, bottom: Int) {
        dragging = true
        targetX = width / (2 * density)
        targetY = bottom / density - 100f
        hint = if (wholeStack) {
            "Drop here or flick down to remove all bubbles"
        } else {
            "Drop here or flick down to remove bubble"
        }
        lastFrame = 0
        invalidate()
    }

    fun follow(x: Float, y: Float) {
        val dx = x / density - targetX
        val dy = y / density - targetY
        val radius = if (hit) 68f else 54f
        val inside = dx * dx + dy * dy <= radius * radius
        if (inside && !hit) performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
        hit = inside
        centerX = if (hit) targetX else x / density
        centerY = if (hit) targetY else y / density
        invalidate()
    }

    fun finish(
        event: MotionEvent,
        x: Float,
        y: Float,
        right: Boolean,
        done: (Boolean) -> Unit,
    ): Boolean {
        val fling = event.rawY - startY > 48 * density &&
            velocity.yVelocity > 1200 * density && velocity.yVelocity > abs(velocity.xVelocity)
        val remove = event.actionMasked == MotionEvent.ACTION_UP && (hit || fling)
        val fromX = centerX
        val fromY = centerY
        val toX = if (remove) targetX else x / density
        val toY = if (remove) targetY else y / density
        onRight = right
        dragging = false
        val dx = toX - fromX
        val dy = toY - fromY
        val distance = hypot(dx, dy)
        val initialDim = dim
        val millis = if (remove) 90L else (77.5f + distance * 0.12f).toLong().coerceAtMost(180L)
        val speed = if (event.actionMasked == MotionEvent.ACTION_UP && distance > 0f) {
            (velocity.xVelocity * dx + velocity.yVelocity * dy) / (density * distance)
        } else {
            0f
        }
        val slope = (speed * millis / (1000f * distance.coerceAtLeast(1f))).coerceIn(0f, 3f)
        val animation = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = millis
            interpolator = LinearInterpolator()
            addUpdateListener {
                val t = it.animatedFraction
                val rest = 1f - t
                val progress = t * (t * (3f - 2f * t) + slope * rest * rest)
                gather = t * t
                centerX = fromX + dx * progress
                centerY = fromY + dy * progress
                dim = initialDim * rest
                if (remove) size = 1f - t * t
                invalidate()
            }
            addListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) {
                    release = null
                    hit = false
                    size = 1f
                    done(remove)
                }
            })
        }
        release = animation
        animation.start()
        return remove
    }

    fun reset() {
        gather = 0f
        dim = 0f
        release?.removeAllListeners()
        release?.cancel()
        release = null
        hit = false
        dragging = false
        size = 1f
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        canvas.scale(density, density)
        val now = drawingTime
        val dt = if (lastFrame == 0L) 0f else (now - lastFrame).coerceAtMost(64) / 1000f
        lastFrame = now
        if (dragging) dim = (dim + dt * 8f).coerceAtMost(1f)
        if (dim > 0f) canvas.drawColor(Color.argb((85 * dim).toInt(), 10, 8, 14))
        if (dragging) drawTarget(canvas)
        var moving = dragging && dim < 1f
        for (i in followers.indices.reversed()) {
            val face = followers[i]
            if (face.step(centerX + offset(i), centerY, dt, 37f / (1f + i * 0.55f))) {
                moving = true
            }
            val x = face.x + gather * (centerX + offset(i) - face.x)
            val y = face.y + gather * (centerY - face.y)
            drawFace(canvas, x, y, face.model)
        }
        drawFace(canvas, centerX, centerY, leader)
        if (moving && dragging) postInvalidateOnAnimation()
    }

    private fun drawFace(canvas: Canvas, x: Float, y: Float, face: BubbleFace) {
        canvas.save()
        canvas.translate(x, y)
        canvas.scale(size, size)
        canvas.drawCircle(0f, 2f, radius + 8f, shadow)
        disc.color = face.fill(dark, launcherFill)
        canvas.drawCircle(0f, 0f, radius, disc)
        canvas.drawCircle(0f, 0f, radius, rim)
        if (face == BubbleFace.LAUNCHER) {
            logo.draw(canvas)
        } else {
            text.color = face.ink(dark)
            text.typeface = if (face.id == null) Typeface.DEFAULT else Typeface.DEFAULT_BOLD
            text.textSize = face.textSize
            canvas.drawText(face.glyph, 0f, -(text.ascent() + text.descent()) / 2, text)
        }
        if (face === leader && badge.isNotEmpty()) drawBadge(canvas)
        canvas.restore()
    }

    private fun drawBadge(canvas: Canvas) {
        fill.color = badgeFill(dark)
        text.color = badgeInk(dark)
        text.typeface = Typeface.DEFAULT_BOLD
        text.textSize = 12.5f
        val width = maxOf(24f, text.measureText(badge) + 14f)
        val top = -radius - 4f
        val left = if (onRight) top else -top - width
        canvas.drawRoundRect(left, top, left + width, top + 24f, 12f, 12f, fill)
        val baseline = top + 12f - (text.ascent() + text.descent()) / 2
        canvas.drawText(badge, left + width / 2, baseline, text)
    }

    private fun drawTarget(canvas: Canvas) {
        canvas.save()
        canvas.translate(targetX, targetY)
        val radius = if (hit) 46f else 36f
        fill.color = if (hit) 0xfff38ba8.toInt() else 0xdd1e1e2e.toInt()
        canvas.drawCircle(0f, 0f, radius, fill)
        fill.color = Color.WHITE
        fill.style = Paint.Style.STROKE
        fill.strokeWidth = 2f
        canvas.drawCircle(0f, 0f, radius, fill)
        fill.strokeWidth = 3f
        canvas.drawLine(-10f, -10f, 10f, 10f, fill)
        canvas.drawLine(-10f, 10f, 10f, -10f, fill)
        fill.style = Paint.Style.FILL
        fill.color = 0xee1e1e2e.toInt()
        text.color = Color.WHITE
        text.textSize = 13f
        val label = if (hit) "Release to remove" else hint
        if (text.measureText(label) + 32f > targetX * 2) text.textSize = 11f
        val half = text.measureText(label) / 2 + 12f
        canvas.drawRoundRect(-half, 55f, half, 85f, 15f, 15f, fill)
        canvas.drawText(label, 0f, 70f - (text.ascent() + text.descent()) / 2, text)
        canvas.restore()
    }
}

private class Follower(val model: BubbleFace) {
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

    fun step(targetX: Float, targetY: Float, dt: Float, frequency: Float): Boolean {
        val dx = x - targetX
        val dy = y - targetY
        if (abs(dx) + abs(dy) < 0.2f && abs(vx) + abs(vy) < 2f) {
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
