package io.jeph.apollo.assistant

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/** Pip asks for the day with every frame, so this only makes a new one when it has changed. */
internal class Calendar {
    private var date = localDate()
    private var day = date.toDay()

    fun today(): Day {
        val now = localDate()
        if (now != date) {
            date = now
            day = now.toDay()
        }
        return day
    }
}

// LocalDate.now() can allocate a Clock on every frame.
private fun localDate() = LocalDate.ofInstant(Instant.now(), ZoneId.systemDefault())

private fun LocalDate.toDay() = Day(year, monthValue, dayOfMonth)
