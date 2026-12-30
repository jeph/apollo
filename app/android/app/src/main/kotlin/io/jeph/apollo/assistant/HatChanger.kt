package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import java.time.LocalDate
import kotlin.random.Random

/** Lets Pip change hats by itself. It has no timer, so it never wakes the device. */
internal class HatChanger(
    private val recall: (LocalDate) -> BubbleMemory,
    private val rotation: () -> HatRotation?,
    private val prepare: (PipHat) -> Unit,
    private val wear: (hat: PipHat, now: Long) -> Unit,
    private val onNewDay: () -> Unit,
    private val random: Random = Random.Default,
    private val clock: () -> Long = System::currentTimeMillis,
    private val today: () -> LocalDate = LocalDate::now
) {
    private var next: PipHat? = null
    private var wasOpened = false

    /** The day that Pip is dressed for, which may be over while nobody has seen him since. */
    var day = today()
        private set
    val isDue get() = day != today() || rotation()?.isDueNow == true
    private val HatRotation.isDueNow get() = isDue(clock(), wasOpened)

    fun changeIfDue() {
        startDay()
        val rotation = rotation()?.takeIf { it.isDueNow } ?: return
        val hat = next?.takeIf(rotation::canPick) ?: rotation.pick(random)
        next = null
        wasOpened = false
        wear(hat, clock())
    }

    /** If Pip [isSeen] on his way in, he keeps his hat until he is back and can show the change. */
    fun assistantOpens(isSeen: Boolean) {
        wasOpened = true
        if (!isSeen) changeIfDue()
    }

    /** The first picture of a hat takes so long that it would hold up the opening assistant. */
    fun prepareNext() {
        rotation()?.let(::prepareFrom)
    }

    /**
     * Whether [changeIfDue] would bring another hat, which it prepares. A new day or the only hat
     * that is left can be due without a change that anyone would see.
     */
    fun prepareAnother(): Boolean {
        val memory = recall(today())
        val picked = memory.hatRotation?.takeIf { it.isDueNow }?.let(::prepareFrom)
        return (picked ?: memory.hat) != recall(day).hat
    }

    private fun prepareFrom(rotation: HatRotation) = next?.takeIf(rotation::canPick)
        ?: rotation.pick(random).also(prepare).also { next = it }

    private fun startDay() {
        val today = today()
        if (day == today) return
        day = today
        onNewDay()
    }
}
