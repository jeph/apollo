package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

class BarDragTest {
    private var bar = ScreenArea(10, 100, 410, 160)
    private val places = mutableListOf<ScreenArea>()
    private val drag = BarDrag(slop = 8, { bar }) {
        bar = it
        places += it
    }

    @Test
    fun shouldFollowTheFingerFromWhereItCameDown() {
        drag.begin(200f, 130f)
        drag.move(190f, 330f)
        drag.move(195f, 430f)

        assertEquals(
            listOf(ScreenArea(0, 300, 400, 360), ScreenArea(5, 400, 405, 460)),
            places
        )
    }

    @Test
    fun shouldStillFollowWhenTheFingerComesBack() {
        drag.begin(200f, 130f)
        drag.move(200f, 330f)
        drag.move(201f, 131f)

        assertEquals(ScreenArea(11, 101, 411, 161), bar)
    }

    @Test
    fun shouldNotTakeATapForADrag() {
        drag.begin(350f, 130f)
        drag.move(353f, 134f)
        val isHeld = drag.isHeld
        drag.end()

        assertEquals(emptyList<ScreenArea>(), places)
        assertEquals(true to false, isHeld to drag.isHeld)
        assertEquals(false, drag.isDragging)
    }

    @Test
    fun shouldStartOverWithTheNextFinger() {
        drag.begin(200f, 130f)
        drag.move(200f, 330f)
        drag.end()
        drag.move(200f, 700f)
        drag.begin(200f, 330f)

        assertEquals(false, drag.isDragging)
        assertEquals(1, places.size)
    }
}
