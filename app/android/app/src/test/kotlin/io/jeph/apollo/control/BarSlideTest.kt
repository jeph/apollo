package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

private class FakeBar : SlidingBar {
    val moves = mutableListOf<String>()
    var onOut: () -> Unit = {}

    override fun slideIn(fromEdge: Boolean) {
        moves += if (fromEdge) "in" else "turn back"
    }

    override fun slideOut(onOut: () -> Unit) {
        moves += "out"
        this.onOut = onOut
    }

    override fun removeAtOnce() {
        moves += "remove"
    }
}

class BarSlideTest {
    private val bar = FakeBar()
    private val slide = BarSlide(bar)

    @Test
    fun shouldOnlySlideWhenControlBeginsAndEnds() {
        repeat(3) { slide.shown() }
        slide.leave()
        bar.onOut()

        assertEquals(listOf("in", "out", "remove"), bar.moves)
    }

    @Test
    fun shouldNotSlideAroundAPicture() {
        slide.shown()
        slide.stepAside()
        slide.shown()

        assertEquals(listOf("in", "remove"), bar.moves)
    }

    @Test
    fun shouldTurnAroundWhenItIsNeededAgainWhileItLeaves() {
        slide.shown()
        slide.leave()
        slide.shown()
        bar.onOut()

        assertEquals(listOf("in", "out", "turn back"), bar.moves)
    }

    @Test
    fun shouldLeaveOnlyOnce() {
        slide.shown()
        repeat(2) { slide.leave() }

        assertEquals(listOf("in", "out"), bar.moves)
    }

    @Test
    fun shouldDisappearAtOnceForAPictureWhileItLeaves() {
        slide.shown()
        slide.leave()
        slide.stepAside()
        bar.onOut()

        assertEquals(listOf("in", "out", "remove"), bar.moves)
    }

    @Test
    fun shouldSlideInAgainAfterControlEndedDuringAPicture() {
        slide.shown()
        slide.stepAside()
        slide.leave()
        slide.shown()

        assertEquals(listOf("in", "remove", "in"), bar.moves)
    }
}
