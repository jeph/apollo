package io.jeph.apollo.overlay

private const val HOLD_DELAY_MS = 100L

/** Notices when a finger stays still, which brings up the X. */
class BubbleHold(private val surface: DragSurface) {
    private var isAwaited = false
    private var x = 0f

    /** Where the finger was still last, or came down. */
    internal var y = 0f
        private set

    fun await(x: Float, y: Float) {
        isAwaited = true
        this.x = x
        this.y = y
        surface.startHoldTimer(HOLD_DELAY_MS)
    }

    /** What the finger does meanwhile, which may start the wait again. */
    fun track(x: Float, y: Float, moves: Boolean) {
        if (!isAwaited) return
        if (moves && !exceedsSlop(x - this.x, y - this.y, surface.slop)) return
        if (moves) await(x, y) else cancel()
    }

    internal fun shift(dx: Float, dy: Float) {
        x += dx
        y += dy
    }

    fun end() {
        isAwaited = false
    }

    fun cancel() {
        if (!isAwaited) return
        isAwaited = false
        surface.stopHoldTimer()
    }
}
