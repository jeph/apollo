package io.jeph.apollo.overlay

import io.jeph.apollo.assistant.orb.MILLIS_PER_SECOND
import kotlin.math.abs
import kotlin.math.hypot

/** How long the X takes to appear. */
const val TARGET_REVEAL_MS = 150L
private const val TARGET_HIDE_SECONDS = 0.15f
private const val TARGET_ACTIVE_FRACTION = 0.9f
private const val TARGET_BOTTOM_INSET = 100f
private const val TARGET_CAPTURE_RADIUS = 54f
private const val TARGET_RELEASE_RADIUS = 68f

/** A bubble that waited longer for a frame goes on as if it had been only this. */
const val MAX_FRAME_MS = 64L
private const val MIN_SINK_MS = 90L
private const val MAX_SINK_MS = 260L
private const val MIN_FLING_DISTANCE = 48
private const val MIN_FLING_SPEED = 1_200

/** The deceleration starts at twice the average speed, so the bubble keeps the one it was let go with. */
private fun sinkMillis(distance: Float, speed: Float) =
    (2 * MILLIS_PER_SECOND * distance / speed.coerceAtLeast(1f)).toLong()
        .coerceIn(MIN_SINK_MS, MAX_SINK_MS)

private fun decelerate(time: Float) = 1f - (1f - time) * (1f - time)

/** Where a bubble is dragged. */
interface DragSurface {
    /** The pixels in a dp. */
    val density: Float

    /** In pixels. A finger that moves less than this is still. */
    val slop: Int

    /** Calls [BubbleHold.end] once, this many [millis] from now. Replaces an earlier timer. */
    fun startHoldTimer(millis: Long)

    fun stopHoldTimer()

    /** The X has just captured the bubble, which the user should feel. */
    fun captured()
}

/**
 * A bubble under a finger or a mouse, and what it does after it was let go. It can also be dropped
 * on an X or flicked down to it. Where it is and where it goes is in dp from the top left corner of
 * the surface. What a finger does is in pixels.
 */
class BubbleDrag(private val surface: DragSurface) {
    val hold = BubbleHold(surface)
    private val density get() = surface.density
    var centerX = 0f
        private set
    var centerY = 0f
        private set
    var targetX = 0f
        private set
    var targetY = 0f
        private set

    /** The bubble is in the X. */
    var isCaptured = false
        private set

    /** How much of the X is there, up to 1. */
    var reveal = 0f
        private set
    private val targetActive get() = reveal >= TARGET_ACTIVE_FRACTION

    /** Shrinks from 1 while the bubble sinks into the X. */
    var size = 1f
        private set

    /** How close others that trail behind have come meanwhile, up to 1. */
    var gather = 0f
        private set

    /** Not while it goes into the X, which nothing can stop. */
    var flight: Flight? = null
    private var sinkSpeed = 0f
    private var sinksFromX = 0f
    private var sinksFromY = 0f
    private var sinksFromReveal = 0f

    fun moveTo(x: Float, y: Float) {
        centerX = x
        centerY = y
    }

    /** The bubble goes on in another area, whose corner is this far away in pixels. */
    internal fun shift(dx: Float, dy: Float) {
        hold.shift(dx, dy)
        centerX += dx / density
        centerY += dy / density
    }

    /** The X appears in the [middle], some way above the [bottom]. */
    fun aim(middle: Float, bottom: Float) {
        targetX = middle / density
        targetY = bottom / density - TARGET_BOTTOM_INSET
    }

    fun follow(x: Float, y: Float) {
        val dx = x / density - targetX
        val dy = y / density - targetY
        val radius = if (isCaptured) TARGET_RELEASE_RADIUS else TARGET_CAPTURE_RADIUS
        val inside = targetActive && dx * dx + dy * dy <= radius * radius
        if (inside && !isCaptured) surface.captured()
        isCaptured = inside
        centerX = if (isCaptured) targetX else x / density
        centerY = if (isCaptured) targetY else y / density
    }

    /** For each frame while the X appears, with the share of [TARGET_REVEAL_MS] that is over. */
    fun revealTarget(time: Float) {
        reveal = decelerate(time)
        if (reveal == 1f) follow(centerX * density, centerY * density)
    }

    /**
     * Whether the bubble goes into the X now that it was let go, with the finger at the height [y].
     * The speeds are in pixels per second.
     */
    fun letGo(y: Float, speedX: Float, speedY: Float): Boolean {
        val falls = y - hold.y > MIN_FLING_DISTANCE * density &&
            speedY > MIN_FLING_SPEED * density &&
            speedY > abs(speedX)
        val isRemoved = targetActive && (isCaptured || falls)
        isCaptured = isCaptured && isRemoved
        sinkSpeed = speedY / density
        return isRemoved
    }

    fun cancel() {
        isCaptured = false
    }

    /** Returns how many milliseconds the bubble takes into the X. */
    fun startSinking(): Long {
        sinksFromX = centerX
        sinksFromY = centerY
        sinksFromReveal = reveal
        return sinkMillis(hypot(targetX - centerX, targetY - centerY), sinkSpeed)
    }

    /** For each frame, with the share of the time that is over. */
    fun sink(time: Float) {
        val t = decelerate(time)
        gather = t * t
        centerX = sinksFromX + (targetX - sinksFromX) * t
        centerY = sinksFromY + (targetY - sinksFromY) * t
        reveal = sinksFromReveal * (1f - t)
        size = 1f - t * t
    }

    /** For each frame, with the [time] since the last one. The platform then moves the bubble. */
    fun advance(time: Float) {
        val flight = flight ?: return
        val seconds = time.coerceAtMost(MAX_FRAME_MS / MILLIS_PER_SECOND)
        flight.advance(seconds)
        reveal = (reveal - seconds / TARGET_HIDE_SECONDS).coerceAtLeast(0f)
    }

    /** Ends the flight or the way into the X. */
    fun stop() {
        flight = null
        gather = 0f
        reveal = 0f
        isCaptured = false
        size = 1f
    }
}
