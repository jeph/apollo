package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import kotlin.test.Test
import kotlin.test.assertEquals

class HolidayHatsTest {
    private fun day(text: String): Day {
        val (year, month, day) = text.split('-').map(String::toInt)
        return Day(year, month, day)
    }

    @Test
    fun shouldHaveAHatForEveryHolidayAndNoOtherDayOfAYear() {
        val lengths = listOf(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
        val days = lengths.flatMapIndexed { month, length ->
            (1..length).map { Day(2026, month + 1, it) }
        }

        val hats = days.mapNotNull { day -> holidayHat(day)?.let { day to it } }

        assertEquals(
            listOf(
                Day(2026, 1, 1) to PipHat.NEWYEAR,
                Day(2026, 2, 14) to PipHat.HEARTS,
                Day(2026, 2, 16) to PipHat.LINCOLN,
                Day(2026, 3, 17) to PipHat.LEPRECHAUN,
                Day(2026, 4, 5) to PipHat.BUNNY,
                Day(2026, 5, 25) to PipHat.POPPIES,
                Day(2026, 6, 19) to PipHat.JUNETEENTH,
                Day(2026, 7, 4) to PipHat.UNCLESAM,
                Day(2026, 9, 7) to PipHat.HARDHAT,
                Day(2026, 10, 31) to PipHat.WITCH,
                Day(2026, 11, 11) to PipHat.GARRISON,
                Day(2026, 11, 26) to PipHat.TURKEY,
                Day(2026, 12, 24) to PipHat.SANTA,
                Day(2026, 12, 25) to PipHat.SANTA,
                Day(2026, 12, 31) to PipHat.NEWYEAR
            ),
            hats
        )
    }

    @Test
    fun shouldFindEasterWheneverItIs() {
        val sundays = listOf(
            "2024-03-31",
            "2025-04-20",
            "2027-03-28",
            "2038-04-25",
            "2049-04-18",
            "2076-04-19",
            "2100-03-28",
            "2285-03-22"
        )

        assertEquals(sundays, sundays.filter { holidayHat(day(it)) == PipHat.BUNNY })
    }

    @Test
    fun shouldCountWeeksInMonthsThatStartOrEndOnTheWeekday() {
        val days = mapOf(
            "2027-05-31" to PipHat.POPPIES,
            "2027-05-24" to null,
            "2025-09-01" to PipHat.HARDHAT,
            "2025-09-08" to null,
            "2027-02-15" to PipHat.LINCOLN,
            "2029-11-22" to PipHat.TURKEY,
            "2029-11-29" to null
        )

        assertEquals(days, days.mapValues { (day) -> holidayHat(day(day)) })
    }
}
