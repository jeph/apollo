package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.Month
import java.time.MonthDay
import java.time.temporal.TemporalAdjusters

private val FIXED = mapOf(
    MonthDay.of(Month.JANUARY, 1) to PipHat.NEWYEAR,
    MonthDay.of(Month.FEBRUARY, 14) to PipHat.HEARTS,
    MonthDay.of(Month.MARCH, 17) to PipHat.LEPRECHAUN,
    MonthDay.of(Month.JUNE, 19) to PipHat.JUNETEENTH,
    MonthDay.of(Month.JULY, 4) to PipHat.UNCLESAM,
    MonthDay.of(Month.OCTOBER, 31) to PipHat.WITCH,
    MonthDay.of(Month.NOVEMBER, 11) to PipHat.GARRISON,
    MonthDay.of(Month.DECEMBER, 24) to PipHat.SANTA,
    MonthDay.of(Month.DECEMBER, 25) to PipHat.SANTA,
    MonthDay.of(Month.DECEMBER, 31) to PipHat.NEWYEAR
)

/** What Pip wears on a major US holiday, or null on any other [day]. */
internal fun holidayHat(day: LocalDate): PipHat? = FIXED[MonthDay.from(day)] ?: when (day) {
    day.inMonth(Month.FEBRUARY, week = 3, DayOfWeek.MONDAY) -> PipHat.LINCOLN
    easter(day.year) -> PipHat.BUNNY
    day.inMonth(Month.MAY, week = LAST, DayOfWeek.MONDAY) -> PipHat.POPPIES
    day.inMonth(Month.SEPTEMBER, week = 1, DayOfWeek.MONDAY) -> PipHat.HARDHAT
    day.inMonth(Month.NOVEMBER, week = 4, DayOfWeek.THURSDAY) -> PipHat.TURKEY
    else -> null
}

private fun LocalDate.inMonth(month: Month, week: Int, weekday: DayOfWeek) =
    LocalDate.of(year, month, 1).with(TemporalAdjusters.dayOfWeekInMonth(week, weekday))

/** The Sunday after the first full moon of spring, as the Gregorian calendar counts it. */
private fun easter(year: Int): LocalDate {
    val century = year / 100
    val moonYear = year % 19
    val moonShift = century - century / 4 - (8 * century + 13) / 25
    val epact = (moonShift + 19 * moonYear + 15) % 30
    val fullMoon = epact - (epact + moonYear / 11) / 29
    return LocalDate.of(year, Month.MARCH, EQUINOX).plusDays(fullMoon.toLong())
        .with(TemporalAdjusters.next(DayOfWeek.SUNDAY))
}

private const val EQUINOX = 21

/** Of the weeks in a month, as [TemporalAdjusters.dayOfWeekInMonth] has it. */
private const val LAST = -1
