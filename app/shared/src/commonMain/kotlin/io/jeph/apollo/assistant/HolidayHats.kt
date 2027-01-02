package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.pip.hat.PipHat

private val FIXED = mapOf(
    Anniversary(month = 1, day = 1) to PipHat.NEWYEAR,
    Anniversary(month = 2, day = 14) to PipHat.HEARTS,
    Anniversary(month = 3, day = 17) to PipHat.LEPRECHAUN,
    Anniversary(month = 6, day = 19) to PipHat.JUNETEENTH,
    Anniversary(month = 7, day = 4) to PipHat.UNCLESAM,
    Anniversary(month = 10, day = 31) to PipHat.WITCH,
    Anniversary(month = 11, day = 11) to PipHat.GARRISON,
    Anniversary(month = 12, day = 24) to PipHat.SANTA,
    Anniversary(month = 12, day = 25) to PipHat.SANTA,
    Anniversary(month = 12, day = 31) to PipHat.NEWYEAR
)

/** What Pip wears on a major US holiday, or null on any other [day]. */
internal fun holidayHat(day: Day): PipHat? = FIXED[Anniversary(day.month, day.day)] ?: when {
    day.isFirst(MONDAY, month = 2, from = 15) -> PipHat.LINCOLN
    day.isEaster -> PipHat.BUNNY
    day.isFirst(MONDAY, month = 5, from = 25) -> PipHat.POPPIES
    day.isFirst(MONDAY, month = 9, from = 1) -> PipHat.HARDHAT
    day.isFirst(THURSDAY, month = 11, from = 22) -> PipHat.TURKEY
    else -> null
}
