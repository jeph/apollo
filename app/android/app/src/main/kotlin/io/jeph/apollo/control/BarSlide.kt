package io.jeph.apollo.control

internal interface SlidingBar {
    /** Slides to its place, from the edge of the screen or from where a slide has taken it. */
    fun slideIn(fromEdge: Boolean)

    fun slideOut(onOut: () -> Unit)

    fun remove()
}

/** Slides the bar in when control begins and out when it ends, and never in between. */
internal class BarSlide(private val bar: SlidingBar) {
    private enum class State { GONE, SHOWN, LEAVING }

    private var state = State.GONE

    fun shown() {
        if (state != State.SHOWN) bar.slideIn(fromEdge = state == State.GONE)
        state = State.SHOWN
    }

    fun leave() {
        if (state != State.SHOWN) return
        state = State.LEAVING
        bar.slideOut {
            if (state != State.LEAVING) return@slideOut
            state = State.GONE
            bar.remove()
        }
    }
}
