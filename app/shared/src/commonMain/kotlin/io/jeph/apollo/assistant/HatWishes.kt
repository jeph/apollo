package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.pip.hat.PipHat

/** The [hat] of a day. The [rotation] is null while Pip keeps it, as on a birthday or a holiday. */
class DayHats(val hat: PipHat?, val rotation: HatRotation?)

/**
 * What the user wants Pip to wear, in the words that Apollo stores: the name of the [usual] hat,
 * after how many minutes it changes, if [every] isn't null, the names that are [leftOut] then, and
 * the [birthday] as in `--03-07`. Pip [changed] hats last at that time.
 */
class HatWishes(
    usual: String?,
    private val every: Long?,
    private val leftOut: String?,
    private val changed: Long?,
    private val birthday: String?,
    private val holidays: Boolean
) {
    private val usual = PipHat.of(usual)

    fun on(day: Day?): DayHats {
        val special = day?.let(::specialHat)
        return DayHats(special ?: usual, if (special == null) rotation() else null)
    }

    private fun specialHat(day: Day) = when {
        birthday?.let(Anniversary::parse)?.isOn(day) == true -> PipHat.CAKE
        holidays -> holidayHat(day)
        else -> null
    }

    private fun rotation(): HatRotation? {
        val every = every ?: return null
        val hats = PipHat.entries.toSet() -
            leftOut.orEmpty().split(',').mapNotNull(PipHat::of).toSet()
        return HatRotation(every, hats, usual, changed).takeIf { hats.isNotEmpty() }
    }
}
