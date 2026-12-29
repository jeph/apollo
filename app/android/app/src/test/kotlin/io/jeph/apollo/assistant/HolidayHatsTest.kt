package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Test

class HolidayHatsTest {
    @Test
    fun shouldHaveAHatForEveryHolidayAndNoOtherDayOfAYear() {
        val hats = LocalDate.of(2026, 1, 1).datesUntil(LocalDate.of(2027, 1, 1)).toList()
            .mapNotNull { day -> holidayHat(day)?.let { day.toString() to it } }

        assertEquals(
            listOf(
                "2026-01-01" to PipHat.NEWYEAR,
                "2026-02-14" to PipHat.HEARTS,
                "2026-02-16" to PipHat.LINCOLN,
                "2026-03-17" to PipHat.LEPRECHAUN,
                "2026-04-05" to PipHat.BUNNY,
                "2026-05-25" to PipHat.POPPIES,
                "2026-06-19" to PipHat.JUNETEENTH,
                "2026-07-04" to PipHat.UNCLESAM,
                "2026-09-07" to PipHat.HARDHAT,
                "2026-10-31" to PipHat.WITCH,
                "2026-11-11" to PipHat.GARRISON,
                "2026-11-26" to PipHat.TURKEY,
                "2026-12-24" to PipHat.SANTA,
                "2026-12-25" to PipHat.SANTA,
                "2026-12-31" to PipHat.NEWYEAR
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

        assertEquals(sundays, sundays.filter { holidayHat(LocalDate.parse(it)) == PipHat.BUNNY })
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

        assertEquals(days, days.mapValues { (day) -> holidayHat(LocalDate.parse(day)) })
    }
}
