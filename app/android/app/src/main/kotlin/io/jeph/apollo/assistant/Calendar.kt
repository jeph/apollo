package io.jeph.apollo.assistant

import java.time.LocalDate

/** Pip asks for the day with every frame, so this only makes a new one when it has changed. */
internal class Calendar {
    private var date = LocalDate.now()
    private var day = date.toDay()

    fun today(): Day {
        val now = LocalDate.now()
        if (now != date) {
            date = now
            day = now.toDay()
        }
        return day
    }
}

private fun LocalDate.toDay() = Day(year, monthValue, dayOfMonth)
