package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import java.time.LocalDate
import kotlin.random.Random

/** Lets Pip change hats by itself. It has no timer, so it never wakes the phone. */
internal class HatChanger(
    private val rotation: () -> HatRotation?,
    private val prepare: (PipHat) -> Unit,
    private val wear: (hat: PipHat, now: Long) -> Unit,
    private val onNewDay: () -> Unit,
    private val random: Random = Random.Default,
    private val clock: () -> Long = System::currentTimeMillis,
    private val today: () -> LocalDate = LocalDate::now
) {
    private var next: PipHat? = null

    /** The day that Pip is dressed for, which may be over while nobody has seen him since. */
    var day = today()
        private set
    val isDue get() = day != today() || rotation()?.isDue(clock()) == true

    fun changeIfDue() = change { it.isDue(clock()) }

    fun assistantOpens() = change { it.isDueOnOpening(clock()) }

    /** The first picture of a hat takes so long that it would hold up the opening assistant. */
    fun prepareNext() {
        val rotation = rotation() ?: return
        if (next?.let(rotation::canPick) == true) return
        next = rotation.pick(random).also(prepare)
    }

    private fun change(isDue: (HatRotation) -> Boolean) {
        startDay()
        val rotation = rotation()?.takeIf(isDue) ?: return
        val hat = next?.takeIf(rotation::canPick) ?: rotation.pick(random)
        next = null
        wear(hat, clock())
    }

    private fun startDay() {
        val today = today()
        if (day == today) return
        day = today
        onNewDay()
    }
}
