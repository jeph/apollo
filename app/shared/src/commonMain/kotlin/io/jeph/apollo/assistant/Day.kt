package io.jeph.apollo.assistant

private const val DAYS_IN_WEEK = 7
private const val SUNDAY = 0
internal const val MONDAY = 1
internal const val THURSDAY = 4
private const val FEBRUARY = 2
private const val MARCH = 3
private const val APRIL = 4
private const val DAYS_IN_MARCH = 31
private const val LEAP_DAY = 29
private const val EQUINOX = 21

/** How far the weekdays of each month are ahead of those of January, in a year that starts in March. */
private val MONTH_SHIFTS = intArrayOf(0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4)

/** A date in the Gregorian calendar, with months and days that count from 1. */
data class Day(val year: Int, val month: Int, val day: Int) {
    /** Counts from Sunday, which is 0. */
    internal val weekday: Int
        get() {
            val year = if (month < MARCH) year - 1 else year
            val leapDays = year / 4 - year / 100 + year / 400
            return (year + leapDays + MONTH_SHIFTS[month - 1] + day) % DAYS_IN_WEEK
        }

    internal val isLeapYear get() = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)

    /** Whether it is the first [weekday] of the month that isn't before the day [from]. */
    internal fun isFirst(weekday: Int, month: Int, from: Int) =
        month == this.month && weekday == this.weekday && day in from until from + DAYS_IN_WEEK

    /** The Sunday after the first full moon of spring, as the Gregorian calendar counts it. */
    internal val isEaster: Boolean
        get() {
            val marchDay = when (month) {
                MARCH -> day
                APRIL -> DAYS_IN_MARCH + day
                else -> return false
            }
            val century = year / 100
            val moonYear = year % 19
            val moonShift = century - century / 4 - (8 * century + 13) / 25
            val epact = (moonShift + 19 * moonYear + 15) % 30
            val fullMoon = EQUINOX + epact - (epact + moonYear / 11) / 29
            return weekday == SUNDAY && marchDay - fullMoon in 1..DAYS_IN_WEEK
        }
}

/** A day that comes every year. */
data class Anniversary(val month: Int, val day: Int) {
    /** February 29 is on February 28 in years without a leap day. */
    fun isOn(date: Day) = when {
        month != date.month -> false
        month == FEBRUARY && day == LEAP_DAY && !date.isLeapYear -> date.day == LEAP_DAY - 1
        else -> day == date.day
    }

    companion object {
        /** Reads `--03-07`, as ISO 8601 writes March 7. */
        fun parse(text: String): Anniversary {
            val (month, day) = text.removePrefix("--").split('-').map(String::toInt)
            return Anniversary(month, day)
        }
    }
}
