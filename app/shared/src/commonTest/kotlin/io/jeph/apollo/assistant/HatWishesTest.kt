package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import kotlin.test.Test
import kotlin.test.assertEquals

class HatWishesTest {
    private fun wishes(birthday: String, usual: String? = null, holidays: Boolean = false) =
        HatWishes(usual, every = null, leftOut = null, changed = null, birthday, holidays)

    @Test
    fun shouldWearTheCakeOnlyOnTheBirthdayWhateverTheUsualHat() {
        val days = listOf(Day(2026, 3, 6), Day(2026, 3, 7), Day(2026, 3, 8), Day(2027, 3, 7))

        assertEquals(
            mapOf(
                "fez" to listOf(PipHat.FEZ, PipHat.CAKE, PipHat.FEZ, PipHat.CAKE),
                "none" to listOf(null, PipHat.CAKE, null, PipHat.CAKE)
            ),
            listOf("fez", "none").associateWith { hat ->
                days.map { wishes(birthday = "--03-07", usual = hat).on(it).hat }
            }
        )
    }

    @Test
    fun shouldWearTheCakeOnABirthdayThatIsAlsoAHoliday() {
        val christmas = Day(2026, 12, 25)

        assertEquals(
            listOf(PipHat.CAKE, PipHat.CAKE, PipHat.SANTA),
            listOf(
                wishes(birthday = "--12-25", holidays = true),
                wishes(birthday = "--12-25", holidays = false),
                wishes(birthday = "--12-24", holidays = true)
            ).map { it.on(christmas).hat }
        )
    }

    @Test
    fun shouldCelebrateALeapDayOnceEveryYear() {
        val days = listOf(
            Day(2027, 2, 27),
            Day(2027, 2, 28),
            Day(2027, 3, 1),
            Day(2028, 2, 28),
            Day(2028, 2, 29),
            Day(2028, 3, 1),
            Day(2100, 2, 28)
        )

        assertEquals(
            listOf(Day(2027, 2, 28), Day(2028, 2, 29), Day(2100, 2, 28)),
            days.filter { wishes(birthday = "--02-29").on(it).hat == PipHat.CAKE }
        )
    }
}
