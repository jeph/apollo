package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import kotlin.random.Random

/** Lets Pip change hats by itself. It has no timer, so it never wakes the phone. */
internal class HatChanger(
    private val rotation: () -> HatRotation?,
    private val prepare: (PipHat) -> Unit,
    private val wear: (hat: PipHat, now: Long) -> Unit,
    private val random: Random = Random.Default,
    private val clock: () -> Long = System::currentTimeMillis
) {
    private var next: PipHat? = null
    val isDue get() = rotation()?.isDue(clock()) == true

    fun changeIfDue() = change { it.isDue(clock()) }

    fun assistantOpens() = change { it.isDueOnOpening(clock()) }

    /** The first picture of a hat takes so long that it would hold up the opening assistant. */
    fun prepareNext() {
        val rotation = rotation() ?: return
        if (next?.let(rotation::canPick) == true) return
        next = rotation.pick(random).also(prepare)
    }

    private fun change(isDue: (HatRotation) -> Boolean) {
        val rotation = rotation()?.takeIf(isDue) ?: return
        val hat = next?.takeIf(rotation::canPick) ?: rotation.pick(random)
        next = null
        wear(hat, clock())
    }
}
