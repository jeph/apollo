package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.Bedtime
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import java.time.LocalDate
import java.time.MonthDay

private const val NEWS_PREFIX = "news."
private const val CHAT_PREFIX = "chat:"
private const val NEVER = -1L

/**
 * What was left for the bubble and the sheet, which start working before Flutter does.
 * [today] can be the user's birthday or a holiday, which have hats of their own.
 */
internal class BubbleMemory(stored: Map<String, *>, today: LocalDate? = null) {
    private val newest = stored.filterKeys { it.startsWith(NEWS_PREFIX) }
        .maxByOrNull { (_, news) -> (news as String).substringBefore(':').toLong() }
        ?.key?.removePrefix(NEWS_PREFIX)
    private val last = stored["last"] as String?
    private val view = stored["view"] as String?
    val hasNews = newest != null

    /** What the sheet showed last. Before its first opening, it has a new chat ready. */
    val showedNewChat = view == null || view == "new"
    val showedChat = view?.startsWith(CHAT_PREFIX) == true

    /** Hermes waits for an answer in the last chat, which the user may have seen already. */
    val needsAnswer = last != null && stored["question"] == last

    /** Since it was dropped on the X, until the assistant opens or a Live call starts. */
    val dismissed = stored[DISMISSED] == true

    /**
     * Since Hang up beside the bubble ended a call or the sheet led to Apollo, until the power
     * button opens the sheet.
     */
    val pinned = stored[PINNED] == true
    val paired = stored["paired"] == true
    val stays = (stored["always"] == true || pinned) && paired && !dismissed

    /** The power button starts a Live call with a new chat, which then needs no keyboard. */
    val opensInLive = stored["apollo.live.opens_in_live"] == true

    private val todaysHat = today?.let { hatFor(it, stored) }
    private val usualHat = PipHat.of(stored[HAT] as String?)
    val hat = todaysHat ?: usualHat

    /** Null while Pip keeps its hat, as it does on a birthday or a holiday. */
    val hatRotation = stored.minutes("pip.hat.every", null)?.let { every ->
        val leftOut = (stored["pip.hat.leftOut"] as String?).orEmpty().split(',').map(PipHat::of)
        val hats = PipHat.entries.toSet() - leftOut.filterNotNull().toSet()
        HatRotation(every, hats, usualHat, stored[HAT_CHANGED] as Long?)
            .takeIf { todaysHat == null && hats.isNotEmpty() }
    }
    val bedtime = Bedtime().let { usual ->
        Bedtime(
            awake = stored.minutes("pip.awake", usual.awake),
            sleepy = stored.minutes("pip.sleepy", usual.sleepy)
        )
    }

    /** The bubble's distance from the right of the screen when the sheet last closed, in dp. */
    val seatFromRight = stored[SEAT_FROM_RIGHT] as Float?

    /** Whether the bubble waits at the edge of the screen. A call never goes without it. */
    fun showsBubble(isLive: Boolean, keepsChat: Boolean) =
        isLive || stays || (keepsChat && !dismissed)

    /** Whether a chat or a Live call still needs Apollo, if only until Hermes is done. */
    fun holdsChat(isLive: Boolean, keepsChat: Boolean, isWorking: Boolean) =
        isLive || isWorking || (keepsChat && !dismissed)

    /** What a tap opens, or null for what the sheet showed last. */
    val chat = when {
        needsAnswer -> last
        newest != null -> newest
        view == null -> last
        else -> null
    }

    fun mood(isWorking: Boolean): OrbMood {
        val isAwaited = needsAnswer || hasNews
        return when {
            isWorking && isAwaited -> OrbMood.WORKING_UNREAD
            isWorking -> OrbMood.WORKING
            isAwaited -> OrbMood.UNREAD
            else -> OrbMood.RESTING
        }
    }

    /** A birthday on February 29 is on February 28 in years without a leap day. */
    private fun hatFor(day: LocalDate, stored: Map<String, *>): PipHat? {
        val birthday = (stored["pip.hat.birthday"] as String?)?.let(MonthDay::parse)
        return when {
            birthday?.atYear(day.year) == day -> PipHat.CAKE
            stored["pip.hat.holidays"] == true -> holidayHat(day)
            else -> null
        }
    }

    private fun Map<String, *>.minutes(key: String, usual: Long?) =
        if (key in this) (this[key] as Long).takeIf { it != NEVER } else usual

    companion object {
        const val FILE = "apollo.assistant"
        const val HAT = "pip.hat"
        const val HAT_CHANGED = "pip.hat.changed"
        const val DISMISSED = "dismissed"
        const val PINNED = "pinned"
        const val SEAT_FROM_RIGHT = "seatFromRight"
    }
}
