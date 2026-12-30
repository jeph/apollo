package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

private const val FORWARD = 4096
private const val BACKWARD = 8192

class ScrollPlanTest {
    private fun scrollable(
        vararg children: ScreenNode,
        scrolls: Map<ScrollDirection, Int>,
        key: String = "list",
        bounds: ScreenArea = fullScreen
    ) = list(*children).copy(key = key, bounds = bounds, scrolls = scrolls)

    private val twoRows = arrayOf(button("One", bounds = row(1)), button("Two", bounds = row(2)))

    @Test
    fun shouldScrollTheLargestAreaByItsOwnAction() {
        val tabs = scrollable(
            button("Tab"),
            scrolls = mapOf(ScrollDirection.RIGHT to 1),
            key = "tabs",
            bounds = row(1)
        )
        val content = scrollable(
            *twoRows,
            scrolls = mapOf(ScrollDirection.DOWN to FORWARD),
            bounds = ScreenArea(0, 200, 1080, 2400)
        )
        val now = sightOf(window(tabs, content))

        val deed = now.scrolling(ScrollDirection.DOWN, element = null).deed as Deed.Act

        assertEquals(FORWARD, deed.actionId)
    }

    @Test
    fun shouldTellWhenAnAreaEndsInTheWantedDirection() {
        val now =
            sightOf(window(scrollable(*twoRows, scrolls = mapOf(ScrollDirection.UP to BACKWARD))))

        val refusal = assertThrows(ActionRefused::class.java) {
            now.scrolling(ScrollDirection.DOWN, element = null)
        }

        assertEquals(AndroidControlError.FAILED to AT_THE_END, refusal.error to refusal.detail)
    }

    @Test
    fun shouldSwipeAgainstTheDirectionWhereNothingOffersToScroll() {
        val now = sightOf(window(button("Open")))

        val deeds = ScrollDirection.entries.map { now.scrolling(it, element = null).deed }

        val top = ScreenPoint(540, 600)
        val bottom = ScreenPoint(540, 1800)
        val left = ScreenPoint(270, 1200)
        val right = ScreenPoint(810, 1200)
        assertEquals(
            listOf(top to bottom, bottom to top, left to right, right to left)
                .map { (from, to) -> Deed.Touch(from, to, TouchManner.SWIPE) },
            deeds
        )
    }

    @Test
    fun shouldNotSwipeOnTheKeyboard() {
        val keyboard = ScreenArea(0, 1200, 1080, 2400)
        val now = sightOf(
            window(button("Open")),
            ScreenWindow(null, keyboard, layer = 2, root = null, kind = WindowKind.KEYBOARD)
        )

        assertEquals(
            Deed.Touch(ScreenPoint(540, 900), ScreenPoint(540, 300), TouchManner.SWIPE),
            now.scrolling(ScrollDirection.DOWN, element = null).deed
        )
    }

    private fun mailBehindMaps(mapsArea: ScreenArea) = sightOf(
        window(button("Open")),
        window(button("Pay"), packageName = "com.maps", bounds = mapsArea, layer = 2)
    )

    @Test
    fun shouldOnlySwipeInTheWindowInUse() {
        val now = mailBehindMaps(mapsArea = ScreenArea(200, 1000, 700, 2400))

        assertEquals(
            Deed.Touch(ScreenPoint(756, 1800), ScreenPoint(756, 600), TouchManner.SWIPE),
            now.scrolling(ScrollDirection.DOWN, element = null).deed
        )
    }

    @Test
    fun shouldNotSwipeInAnotherAppThatCoversTheWindowInUse() {
        val now = mailBehindMaps(mapsArea = ScreenArea(0, 1000, 1080, 2400))

        val refusal = assertThrows(ActionRefused::class.java) {
            now.scrolling(ScrollDirection.DOWN, element = null)
        }

        assertEquals(
            AndroidControlError.FAILED to "Something covers the area to scroll.",
            refusal.error to refusal.detail
        )
    }

    @Test
    fun shouldOnlyCountAnAreaAsStillWhenNothingInItMoved() {
        val lister = newLister()
        val before = lister.list(screenOf(*twoRows))
        val same = lister.list(screenOf(*twoRows))
        val moved = lister.list(
            screenOf(
                button("One", bounds = ScreenArea(0, 50, 1080, 150)),
                button("Two", bounds = ScreenArea(0, 150, 1080, 250))
            )
        )

        assertEquals(
            listOf(true, false),
            listOf(same, moved).map { it.standsStillSince(before, fullScreen) }
        )
    }
}
