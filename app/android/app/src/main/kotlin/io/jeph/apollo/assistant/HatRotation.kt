package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import kotlin.random.Random

/**
 * The [hats] that Pip picks from by itself, and the one it wears. It changes [every] so many
 * minutes, or once for every use of the assistant if that is zero. It [changed] last at that time.
 */
internal data class HatRotation(
    private val every: Long,
    private val hats: Set<PipHat>,
    private val worn: PipHat?,
    private val changed: Long?
) {
    /** [wasOpened] says whether the assistant has opened since the last change. */
    fun isDue(now: Long, wasOpened: Boolean) =
        worn !in hats || if (every == 0L) wasOpened else !isRecent(now)

    /** The user can also set the clock back. */
    private fun isRecent(now: Long) =
        changed != null && now - changed in 0 until every * MILLIS_PER_MINUTE

    fun canPick(hat: PipHat) = hat in hats && (hat != worn || hats.size == 1)

    fun pick(random: Random) = hats.filter(::canPick).random(random)
}

private const val MILLIS_PER_MINUTE = 60_000L
