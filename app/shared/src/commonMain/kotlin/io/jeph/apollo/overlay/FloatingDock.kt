package io.jeph.apollo.overlay

import io.jeph.apollo.assistant.orb.MILLIS_PER_SECOND

/** A mouse moves less by accident than a finger. */
private const val MOUSE_SLOP = 4

/**
 * A docked bubble in a small window that moves along with it. Everything is in dp from the top left
 * corner of the part of a display that it can rest in, which [enter] has to name first. Nothing
 * here calls back, so the platform looks what has changed after each call.
 */
class FloatingDock(val place: DockPlace) {
    private val grip = Grip()
    val bubble = BubbleDrag(grip)
    private val stage = Stage()
    private val dock = BubbleDock(grip, bubble, stage, home = { place })
    private val hold = Countdown()
    private val reveal = Countdown()
    private val sinking = Countdown()

    /** Without animations, the bubble is where it goes at once. */
    var isAnimated = true
        set(value) {
            field = value
            if (!value) finish()
        }

    /** It went into the X. */
    var isGone = false
        private set

    /** How often the bubble came into the X, which the user should feel. */
    var captures = 0
        private set

    val isDragged get() = dock.isDragged

    /** It changes with time and needs [advance] for each frame. */
    val isMoving
        get() = hold.isRunning || reveal.isRunning || sinking.isRunning || bubble.flight != null

    /** Docks the bubble at once in an area of this size, which can be another one or a changed one. */
    fun enter(width: Float, height: Float) {
        stage.width = width
        stage.height = height
        isGone = false
        dock.reposition()
    }

    /**
     * The user dragged the bubble into the area of another display. Every point and touch counts
     * this much more from there.
     */
    fun cross(width: Float, height: Float, dx: Float, dy: Float) {
        stage.width = width
        stage.height = height
        dock.changeArea(dx, dy)
    }

    /** The bubble flies home from here, where the user can catch it. */
    fun flyHome(x: Float, y: Float) {
        bubble.moveTo(x, y)
        dock.fly()
    }

    /** As [BubbleDock.touch]. The speeds are in dp per second. */
    fun touch(phase: TouchPhase, x: Float, y: Float, speedX: Float, speedY: Float): Boolean {
        val isOurs = !isGone && dock.takes(phase, dx = 0f, dy = 0f)
        return isOurs && dock.touch(phase, x, y, speedX, speedY)
    }

    /** For each frame while it [isMoving], with the [seconds] since the last one. */
    fun advance(seconds: Float) {
        if (hold.advance(seconds) == 1f) {
            dock.held()
            reveal.start(TARGET_REVEAL_MS)
            if (!isAnimated) finish()
        }
        reveal.advance(seconds)?.let(bubble::revealTarget)
        sinking.advance(seconds)?.let {
            bubble.sink(it)
            if (it == 1f) sunk()
        }
        bubble.flight?.let {
            bubble.advance(seconds)
            bubble.moveTo(it.x.position, it.y.position)
            if (it.hasLanded) dock.reposition()
        }
    }

    private fun finish() {
        if (reveal.isRunning) {
            reveal.stop()
            bubble.revealTarget(1f)
        }
        if (bubble.flight != null) dock.reposition()
        if (sinking.isRunning) sunk()
    }

    private fun sunk() {
        dock.stop()
        isGone = true
    }

    private inner class Grip : DragSurface {
        override val density = 1f
        override val slop = MOUSE_SLOP

        override fun startHoldTimer(millis: Long) = hold.start(millis)

        override fun stopHoldTimer() = hold.stop()

        override fun captured() {
            captures++
        }
    }

    private inner class Stage : DockStage {
        override var width = 0f
        override var height = 0f
        override val bubbleX get() = bubble.centerX
        override val bubbleY get() = bubble.centerY

        override fun measure() = Unit

        override fun stop() {
            bubble.hold.cancel()
            reveal.stop()
            sinking.stop()
            bubble.stop()
        }

        override fun rest(x: Float, y: Float) = bubble.moveTo(x, y)

        override fun lift(x: Float, y: Float) = bubble.aim(width / 2, height)

        override fun drag(x: Float, y: Float) = bubble.follow(x, y)

        override fun fly(flight: Flight) {
            reveal.stop()
            if (isAnimated) bubble.flight = flight else dock.reposition()
        }

        override fun sink(right: Boolean) {
            reveal.stop()
            sinking.start(bubble.startSinking())
            if (!isAnimated) sunk()
        }
    }
}

/** Counts how much of a time is over, frame by frame. */
private class Countdown {
    private var length = 0f
    private var elapsed = 0f
    var isRunning = false
        private set

    fun start(millis: Long) {
        length = millis / MILLIS_PER_SECOND
        elapsed = 0f
        isRunning = true
    }

    fun stop() {
        isRunning = false
    }

    /** Returns the share that is over now, and exactly 1 for the last frame. */
    fun advance(seconds: Float): Float? {
        if (!isRunning) return null
        elapsed += seconds
        isRunning = elapsed < length
        return if (isRunning) elapsed / length else 1f
    }
}
