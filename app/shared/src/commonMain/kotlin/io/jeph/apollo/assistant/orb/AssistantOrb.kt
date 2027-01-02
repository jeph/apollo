package io.jeph.apollo.assistant.orb

import io.jeph.apollo.assistant.orb.pip.PipFigure
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.drawing.Pen
import io.jeph.apollo.drawing.Studio

/**
 * The assistant's bubble, which is Pip in the [hat] that the user chose. [prepare] gets a hat ready
 * to be drawn.
 */
class AssistantOrb(
    studio: Studio,
    hat: PipHat? = null,
    bedtime: Bedtime = Bedtime(),
    private val prepare: (PipHat?) -> Unit
) {
    private val pip = PipFigure(studio, hat).apply { sleepAt(bedtime) }
    var bedtime = bedtime
        set(value) {
            field = value
            pip.sleepAt(value)
        }
    var hat = hat
        set(value) {
            if (field == value) return
            field = value
            pip.wear(value)
        }

    var edge
        get() = pip.edge
        set(value) {
            if (pip.edge != value) pip.edge = value
        }
    var live by pip::live
    var mood by pip::mood
    val wand by pip::wand
    val isPerforming by pip::isPerforming
    val isReadyForHat by pip::isReadyForHat
    val isChangingHats by pip::isChangingHats
    val pop by pip::pop

    /** It moves farther out than it usually does. */
    val needsRoom get() = isChangingHats || pop.isPlaying

    fun touch() = pip.touch()

    fun getReadyForHat() = pip.getReadyForHat()

    /** Gets the new hat ready first, which can take a moment that would show during the move. */
    fun showHatChange(from: PipHat?) {
        if (pip.showHatChange(from)) prepare(hat)
    }

    fun settleLive() = pip.settleLive()

    /** A silent bubble hardly moves, or not at all, so a sound has to [wake] it. */
    fun hear(user: Float, voice: Float, wake: () -> Unit) {
        pip.hear(user, voice)
        if (maxOf(user, voice) > 0f && pip.settled) wake()
    }

    fun drawWand(pen: Pen, place: OrbPlace) = pip.drawWand(pen, place)

    /**
     * [spot] is where the bubble is on the screen, or null while something else moves it. While it is
     * [still], it doesn't move by itself. Returns how many frames a second it needs from now on, or
     * null if it looks the same until something changes. [now] is in milliseconds, of a clock that
     * never goes back.
     */
    fun draw(
        pen: Pen,
        place: OrbPlace,
        now: Long,
        device: Device,
        still: Boolean,
        spot: OrbPlace?
    ): Int? {
        val isAnimated = device.isAnimated
        if (isAnimated) {
            pip.advance(now, spot, rolling = !still && !device.isSaving)
        } else {
            pip.jumpToMood()
        }
        pip.draw(pen, place)
        return if (isAnimated) pip.frameRate else null
    }
}
