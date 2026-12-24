package io.jeph.apollo.control

internal interface SlidingBar {
    /** Slides to its place, from the edge of the screen or from where a slide has taken it. */
    fun slideIn(fromEdge: Boolean)

    fun slideOut(onOut: () -> Unit)

    fun removeAtOnce()
}

/** Slides the bar in when control begins and out when it ends, and never in between. */
internal class BarSlide(private val bar: SlidingBar) {
    private enum class State { GONE, ASIDE, SHOWN, LEAVING }

    private var state = State.GONE

    fun shown() {
        val previous = state
        state = State.SHOWN
        when (previous) {
            State.GONE -> bar.slideIn(fromEdge = true)
            State.LEAVING -> bar.slideIn(fromEdge = false)
            State.ASIDE, State.SHOWN -> Unit
        }
    }

    fun leave() {
        val isOnScreen = state == State.SHOWN || state == State.LEAVING
        if (!isOnScreen) state = State.GONE
        if (state != State.SHOWN) return
        state = State.LEAVING
        bar.slideOut {
            if (state != State.LEAVING) return@slideOut
            state = State.GONE
            bar.removeAtOnce()
        }
    }

    fun stepAside() {
        when (state) {
            State.SHOWN -> state = State.ASIDE
            State.LEAVING -> state = State.GONE
            State.GONE, State.ASIDE -> return
        }
        bar.removeAtOnce()
    }
}
