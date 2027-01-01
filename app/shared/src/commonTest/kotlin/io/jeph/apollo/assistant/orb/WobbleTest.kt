package io.jeph.apollo.assistant.orb

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

private const val FRAME = 1f / 60

class WobbleTest {
    private val wobble = Wobble(stiffness = 120f, friction = 9f)

    @Test
    fun shouldOvershootItsTargetAndThenRestOnIt() {
        val way = List(300) {
            wobble.advance(targetX = 1f, targetY = 0f, seconds = FRAME)
            wobble.x
        }

        assertTrue(way.max() > 1.2f, "gets to ${way.max()}")
        assertEquals(1f, way.last())
    }

    @Test
    fun shouldBeStillOnlyOnceItIsBackInTheMiddle() {
        repeat(300) { wobble.advance(targetX = 1f, targetY = 0f, seconds = FRAME) }
        val stillAway = wobble.still
        repeat(300) { wobble.advance(targetX = 0f, targetY = 0f, seconds = FRAME) }

        assertEquals(listOf(false, true), listOf(stillAway, wobble.still))
    }

    @Test
    fun shouldNotFlyOffAfterALongPause() {
        wobble.advance(targetX = 1f, targetY = -1f, seconds = 3_600f)

        assertTrue(wobble.x in 0f..1.5f, "gets to ${wobble.x}")
        assertEquals(-wobble.x, wobble.y)
    }
}
