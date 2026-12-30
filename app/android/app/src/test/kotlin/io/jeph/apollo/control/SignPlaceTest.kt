package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

private const val FROM_END = 100

class SignPlaceTest {
    private val clear = ScreenArea(0, 100, 1080, 2300)

    private fun places(scrolled: ScreenArea, clear: ScreenArea = this.clear) =
        ScrollDirection.entries.associateWith { signPlace(it, scrolled, clear, FROM_END) }

    @Test
    fun shouldStandAtTheEndWhereMoreContentIs() {
        assertEquals(
            mapOf(
                ScrollDirection.UP to ScreenPoint(540, 300),
                ScrollDirection.DOWN to ScreenPoint(540, 1900),
                ScrollDirection.LEFT to ScreenPoint(100, 1100),
                ScrollDirection.RIGHT to ScreenPoint(980, 1100)
            ),
            places(ScreenArea(0, 200, 1080, 2000))
        )
    }

    @Test
    fun shouldStandInTheMiddleOfAnAreaThatIsTooSmall() {
        val tabs = ScreenArea(0, 200, 1080, 300)

        assertEquals(
            listOf(ScreenPoint(540, 250), ScreenPoint(540, 250)),
            places(tabs).run {
                listOf(getValue(ScrollDirection.UP), getValue(ScrollDirection.DOWN))
            }
        )
    }

    @Test
    fun shouldStandBesideTheBarOfApollo() {
        val atTop = ScreenArea(40, 120, 1040, 280)
        val atBottom = ScreenArea(40, 2100, 1040, 2260)

        assertEquals(
            listOf(380, 2000),
            listOf(
                places(fullScreen, clear.besides(atTop)).getValue(ScrollDirection.UP).y,
                places(fullScreen, clear.besides(atBottom)).getValue(ScrollDirection.DOWN).y
            )
        )
    }

    @Test
    fun shouldStayOnTheScreenWhenTheAreaIsAllBehindSomething() {
        assertEquals(
            ScreenPoint(540, 2200),
            places(ScreenArea(0, 2310, 1080, 2400)).getValue(ScrollDirection.DOWN)
        )
    }
}
