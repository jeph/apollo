package io.jeph.apollo.pilot

import io.jeph.apollo.control.AndroidKey
import io.jeph.apollo.control.Attempt
import io.jeph.apollo.control.Deed
import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.control.ScreenPoint
import io.jeph.apollo.control.TouchManner
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class PilotPhoneTest {
    private class Field : Keystrokes {
        val log = mutableListOf<String>()
        var hasCursor = { true }

        private fun note(what: String) = hasCursor().also { if (it) log += what }

        override fun press(key: String, held: Set<String>) =
            note("press ${(held + key).joinToString("+")}")

        override fun type(text: String) = note("type $text")

        override fun enter() = note("enter")
    }

    private val deeds = mutableListOf<Deed>()
    private val field = Field()
    private var freedom = Freedom.USE
    private var departures = 0
    private var isInTheWay = false

    private fun TestScope.phone() = PilotPhone(
        hands = {
            deeds += it
            Attempt.Done
        },
        field,
        PictureFrame(width = 100, height = 200),
        room = { _, touch -> if (isInTheWay) Miss.BLOCKED else touch() },
        PilotReach(
            display = { ScreenArea(0, 0, 200, 400) },
            freedom = { freedom },
            leaveApollo = {
                departures++
                true
            },
            awaitRest = {},
            now = { currentTime }
        )
    )

    private suspend fun PilotPhone.tap() =
        touch(PicturePoint(10, 20), PicturePoint(10, 20), TouchManner.TAP)

    @Test
    fun shouldTouchTheDisplayWhereSkydivePointsInItsPicture() = runTest {
        assertEquals(null, phone().tap())

        val place = ScreenPoint(21, 41)
        assertEquals(listOf(Deed.Touch(place, place, TouchManner.TAP)), deeds)
        assertEquals(0, currentTime)
    }

    @Test
    fun shouldNotTouchWhatStaysInTheWay() = runTest {
        isInTheWay = true

        assertEquals(Miss.BLOCKED, phone().tap())
        assertEquals(emptyList<Deed>(), deeds)
    }

    @Test
    fun shouldDoNothingWhileTheSheetOrTheLockScreenIsOpen() = runTest {
        freedom = Freedom.NOTHING
        val phone = phone()

        val misses = listOf(
            phone.tap(),
            phone.type("Olá"),
            phone.press("escape", emptySet()),
            phone.press("win", emptySet()),
            phone.press("a", setOf("ctrl"))
        )

        assertEquals(List(5) { Miss.BLOCKED }, misses)
        assertEquals(emptyList<Any>(), deeds + field.log)
        assertEquals(0, departures)
    }

    @Test
    fun shouldOnlyLeaveApolloWhenItIsOpen() = runTest {
        freedom = Freedom.LEAVE
        val phone = phone()

        val uses = listOf(
            phone.tap(),
            phone.scroll(PicturePoint(50, 100), 0, 50),
            phone.type("Olá"),
            phone.press("enter", emptySet()),
            phone.press("a", setOf("ctrl"))
        )
        val back = phone.press("escape", emptySet())
        val home = phone.press("win", emptySet())

        assertEquals(List(5) { Miss.BLOCKED }, uses)
        assertEquals(emptyList<String>(), field.log)
        assertEquals(null to null, back to home)
        assertEquals(1, departures)
        assertEquals(listOf(Deed.Press(AndroidKey.HOME)), deeds)
    }

    @Test
    fun shouldPressKeysWhereTheyBelong() = runTest {
        val phone = phone()

        phone.press("escape", emptySet())
        phone.press("é", emptySet())
        phone.press("enter", emptySet())
        phone.press("a", setOf("ctrl"))

        assertEquals(listOf(Deed.Press(AndroidKey.BACK)), deeds)
        assertEquals(listOf("type é", "enter", "press ctrl+a"), field.log)
    }

    @Test
    fun shouldTypeAtOnceUnlessATapMayStillMoveTheCursor() = runTest {
        val phone = phone()

        phone.type("one")
        val untouched = currentTime
        phone.tap()
        phone.type("two")

        assertEquals(0L to 250L, untouched to currentTime)
        assertEquals(listOf("type one", "type two"), field.log)
    }

    @Test
    fun shouldWaitForTheCursorButNotForever() = runTest {
        val phone = phone()
        field.hasCursor = { currentTime >= 300 }
        val late = phone.type("Lisbon")
        field.hasCursor = { false }
        val never = phone.type("Porto")

        assertEquals(null to Miss.FAILED, late to never)
        assertEquals(listOf("type Lisbon"), field.log)
    }

    @Test
    fun shouldKeepAScrollingFingerAwayFromTheEdges() {
        assertEquals(1000 to 300, glide(at = 1000, distance = -700, edge = 1568))
        assertEquals(1427 to 141, glide(at = 1500, distance = -9_000, edge = 1568))
        assertEquals(141 to 541, glide(at = 0, distance = 400, edge = 1568))
    }
}
