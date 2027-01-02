@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import io.jeph.apollo.assistant.Day
import io.jeph.apollo.assistant.DayHats
import io.jeph.apollo.assistant.HatChanger
import io.jeph.apollo.assistant.HatWishes
import io.jeph.apollo.assistant.orb.AssistantOrb
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import kotlin.experimental.ExperimentalNativeApi
import kotlin.random.Random
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.CPointer
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.UShortVar

/** Lets Pip change hats by himself. Dart knows the time, and has the shaders of a hat ready. */
internal class PipHats(private val orb: AssistantOrb) {
    private var now = 0L
    private var today = Day(year = 1970, month = 1, day = 1)
    private var wishes: (usual: String?, changed: Long?) -> HatWishes =
        { usual, changed -> HatWishes(usual, null, null, changed, null, false) }
    private var stored = wishes(null, null)
    private var dressed = stored.on(today)
    private var picked: PipHat? = null
    private val changer by lazy {
        HatChanger(
            recall = { stored.on(it) },
            rotation = { dressed.rotation },
            prepare = {},
            wear = { hat, now ->
                picked = hat
                stored = wishes(hat.name.lowercase(), now)
                dress()
            },
            onNewDay = ::dress,
            random = Random.Default,
            clock = { now },
            today = { today }
        )
    }
    val hat get() = dressed.hat
    val next get() = changer.nextHat()

    /** While somebody sees him, he finishes what he does first. */
    fun isDue(isSeen: Boolean) = changer.isDue && !(isSeen && orb.isPerforming)

    fun tellTime(now: Long, today: Day) {
        this.now = now
        this.today = today
    }

    fun wish(
        usual: String?,
        changed: Long?,
        wishes: (usual: String?, changed: Long?) -> HatWishes
    ) {
        this.wishes = wishes
        stored = wishes(usual, changed)
        dressed = stored.on(changer.day)
    }

    fun assistantOpens() = changer.assistantOpens(isSeen = true)

    /** Returns the hat to store, if he picked it himself. */
    fun change(isSeen: Boolean): PipHat? {
        if (isSeen && !orb.isReadyForHat && changer.prepareAnother()) {
            orb.getReadyForHat()
            return null
        }
        val before = orb.hat
        picked = null
        changer.changeIfDue()
        if (isSeen && orb.hat != before) orb.showHatChange(before)
        return picked
    }

    private fun dress() {
        dressed = stored.on(changer.day)
        orb.hat = dressed.hat
    }
}

private fun PipHat?.number() = this?.ordinal ?: NOTHING

private fun COpaquePointer.hats() = pip().hats

/** Comes before everything else here that goes by the time. */
@CName("apollo_pip_tell_time")
fun tellTime(pip: COpaquePointer, now: Long, year: Int, month: Int, day: Int) =
    forDart(otherwise = Unit) { pip.hats().tellTime(now, Day(year, month, day)) }

/** Takes what the user wants in the words that Apollo stores, and returns the hat for now. */
@CName("apollo_pip_wish")
fun wish(
    pip: COpaquePointer,
    usual: CPointer<UShortVar>,
    usualLength: Int,
    changed: Long,
    every: Int,
    leftOut: CPointer<UShortVar>,
    leftOutLength: Int,
    birthday: CPointer<UShortVar>,
    birthdayLength: Int,
    holidays: Boolean
): Int = forDart(otherwise = NOTHING) {
    val minutes = every.takeIf { it != NOTHING }?.toLong()
    val without = leftOut.readText(leftOutLength)
    val born = birthday.readText(birthdayLength).ifEmpty { null }
    pip.hats().run {
        wish(usual.readText(usualLength), changed.takeIf { it != NOTHING.toLong() }) { hat, time ->
            HatWishes(hat, minutes, without, time, born, holidays)
        }
        hat.number()
    }
}

@CName("apollo_pip_assistant_opens")
fun assistantOpens(pip: COpaquePointer) = forDart(otherwise = Unit) { pip.hats().assistantOpens() }

@CName("apollo_pip_is_hat_due")
fun isHatDue(pip: COpaquePointer, isSeen: Boolean): Boolean =
    forDart(otherwise = false) { pip.hats().isDue(isSeen) }

/** The hat that `apollo_pip_change_hat` would bring. */
@CName("apollo_pip_next_hat")
fun nextHat(pip: COpaquePointer): Int = forDart(otherwise = NOTHING) { pip.hats().next.number() }

/** Returns the hat to store, or -1. He may have to wake up first, and then it is still due. */
@CName("apollo_pip_change_hat")
fun changeHat(pip: COpaquePointer, isSeen: Boolean): Int =
    forDart(otherwise = NOTHING) { pip.hats().change(isSeen).number() }

@CName("apollo_pip_hat")
fun hat(pip: COpaquePointer): Int = forDart(otherwise = NOTHING) { pip.pip().orb.hat.number() }
