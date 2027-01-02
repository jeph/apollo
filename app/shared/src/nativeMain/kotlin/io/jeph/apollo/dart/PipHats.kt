@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import io.jeph.apollo.assistant.BubbleMemory
import io.jeph.apollo.assistant.Day
import io.jeph.apollo.assistant.HatChanger
import io.jeph.apollo.assistant.orb.AssistantOrb
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import kotlin.experimental.ExperimentalNativeApi
import kotlin.random.Random
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.ExperimentalForeignApi

/**
 * What Pip remembers, and the hats he changes by himself. Dart knows the time, and has the shaders
 * of a hat ready.
 */
internal class PipHats(private val orb: AssistantOrb) {
    private var now = 0L
    private var today = Day(year = 1970, month = 1, day = 1)
    private var stored = emptyMap<String, Any?>()
    var memory = BubbleMemory(stored)
        private set
    private var picked: PipHat? = null
    private val changer by lazy {
        HatChanger(
            recall = { BubbleMemory(stored, it).hats },
            rotation = { memory.hats.rotation },
            prepare = {},
            wear = { hat, now ->
                picked = hat
                stored += mapOf(
                    BubbleMemory.HAT to hat.name.lowercase(),
                    BubbleMemory.HAT_CHANGED to now
                )
                dress()
            },
            onNewDay = ::dress,
            random = Random.Default,
            clock = { now },
            today = { today }
        )
    }
    val next get() = changer.nextHat()

    /** While somebody sees him, he finishes what he does first. */
    fun isDue(isSeen: Boolean) = changer.isDue && !(isSeen && orb.isPerforming)

    fun tellTime(now: Long, today: Day) {
        this.now = now
        this.today = today
    }

    /** Pip keeps his hat until Dart has the shaders of another. */
    fun recall(stored: Map<String, Any?>) {
        memory = BubbleMemory(stored, changer.day)
        this.stored = stored
        orb.bedtime = memory.bedtime
    }

    fun dismiss(isDismissed: Boolean): Boolean {
        if (memory.dismissed == isDismissed) return false
        stored += BubbleMemory.DISMISSED to isDismissed
        if (isDismissed) stored -= BubbleMemory.PINNED
        memory = BubbleMemory(stored, changer.day)
        return true
    }

    /** Before Apollo is paired, there is nothing to stay for. */
    fun pin(isPinned: Boolean): Boolean {
        if (memory.pinned == isPinned || (isPinned && !memory.paired)) return false
        stored += BubbleMemory.PINNED to isPinned
        memory = BubbleMemory(stored, changer.day)
        return true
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
        memory = BubbleMemory(stored, changer.day)
        orb.hat = memory.hats.hat
    }
}

internal fun PipHat?.number() = this?.ordinal ?: NOTHING

internal fun COpaquePointer.hats() = pip().hats

/** Comes before everything else here that goes by the time. */
@CName("apollo_pip_tell_time")
fun tellTime(pip: COpaquePointer, now: Long, year: Int, month: Int, day: Int) =
    forDart(otherwise = Unit) { pip.hats().tellTime(now, Day(year, month, day)) }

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
