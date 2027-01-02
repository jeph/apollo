package io.jeph.apollo.pilot

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

private const val LIGHT = 0xf2ffffff.toInt()
private const val DARK = 0xe61e1e2e.toInt()
private const val BLACK = 0xff000000.toInt()
private const val WHITE = 0xffffffff.toInt()

class InkColorsTest {
    @Test
    fun shouldReadTheColorsThatSkydiveNames() {
        assertEquals(
            listOf(0xffdc2626.toInt(), 0xff12abef.toInt(), 0x8012abef.toInt()),
            listOf("red", "#12abEF", "#12abEF80").map(::inkColor)
        )
        listOf(null, "", "primary", "#123", "#12abeg", "x#12abef").forEach {
            assertNull(inkColor(it), it)
        }
    }

    @Test
    fun shouldLetAMarkerShineThrough() {
        assertEquals(
            listOf(0x80facc15.toInt(), 0x80ffff00.toInt(), 0x8012abef.toInt()),
            listOf("yellow", "primary", "#12abef10").map(::markerColor)
        )
    }

    @Test
    fun shouldKeepWritingReadable() {
        assertEquals(
            listOf(
                TextColors(BLACK, LIGHT),
                TextColors(0xffdc2626.toInt(), LIGHT),
                TextColors(WHITE, DARK),
                TextColors(WHITE, 0xff0a6cff.toInt()),
                TextColors(BLACK, 0xfffacc15.toInt())
            ),
            listOf(
                textColors(null, null),
                textColors("red", "primary"),
                textColors("white", null),
                textColors("primary", "blue"),
                textColors("secondary", "yellow")
            )
        )
    }
}
