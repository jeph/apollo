@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import io.jeph.apollo.assistant.orb.Bedtime
import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
import io.jeph.apollo.assistant.orb.OrbEdge
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.pip.PopMove
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import kotlin.experimental.ExperimentalNativeApi
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.ExperimentalForeignApi

@CName("apollo_pip_wear")
fun wear(pip: COpaquePointer, hat: Int) = forDart(otherwise = Unit) {
    pip.pip().orb.hat = PipHat.entries.getOrNull(hat)
}

@CName("apollo_pip_sleep_at")
fun sleepAt(pip: COpaquePointer, awake: Int, sleepy: Int) = forDart(otherwise = Unit) {
    pip.pip().orb.bedtime = Bedtime(
        awake = awake.takeIf { it != NOTHING }?.toLong(),
        sleepy = sleepy.takeIf { it != NOTHING }?.toLong()
    )
}

@CName("apollo_pip_feel")
fun feel(pip: COpaquePointer, mood: Int) = forDart(otherwise = Unit) {
    pip.pip().orb.mood = OrbMood.entries[mood]
}

/** The [look] is that of a Live call. */
@CName("apollo_pip_live")
fun live(
    pip: COpaquePointer,
    look: Int,
    isHermesWorking: Boolean,
    isMuted: Boolean,
    isOnHold: Boolean
) = forDart(otherwise = Unit) {
    pip.pip().orb.live = LiveLook.entries.getOrNull(look)?.let {
        BubbleLook(it, isHermesWorking, isMuted, isOnHold)
    }
}

/** Leaves nothing of a Live look behind for when he is next drawn. */
@CName("apollo_pip_settle_live")
fun settleLive(pip: COpaquePointer) = forDart(otherwise = Unit) { pip.pip().orb.settleLive() }

@CName("apollo_pip_turn")
fun turn(pip: COpaquePointer, edge: Int) = forDart(otherwise = Unit) {
    pip.pip().orb.edge = OrbEdge.entries.getOrNull(edge)
}

/** Returns how many seconds it takes. */
@CName("apollo_pip_pop")
fun pop(pip: COpaquePointer, move: Int): Float = forDart(otherwise = 0f) {
    val pop = pip.pip().orb.pop
    val next = PopMove.entries.getOrNull(move)
    if (next == null) pop.stop() else pop.start(next)
    next?.seconds ?: 0f
}

@CName("apollo_pip_is_leaving")
fun isLeaving(pip: COpaquePointer): Boolean =
    forDart(otherwise = false) { pip.pip().orb.pop.isLeaving }
