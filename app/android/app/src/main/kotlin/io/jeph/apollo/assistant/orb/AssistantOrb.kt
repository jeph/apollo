package io.jeph.apollo.assistant.orb

import android.content.res.Resources
import android.graphics.Canvas
import io.jeph.apollo.assistant.orb.pip.PipFigure
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.assistant.orb.pip.pipStudio
import io.jeph.apollo.drawing.CanvasPen
import io.jeph.apollo.overlay.FrameLoop

/** The assistant's bubble, which is Pip in the [hat] that the user chose. */
internal class AssistantOrb(
    private val resources: Resources,
    hat: PipHat? = null,
    bedtime: Bedtime = Bedtime()
) {
    private val pen = CanvasPen()
    private val pip = PipFigure(pipStudio(resources), hat).apply { sleepAt(bedtime) }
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
        if (pip.showHatChange(from)) resources.drawPipUnseen(hat)
    }

    fun settleLive() = pip.settleLive()

    /** A silent bubble hardly moves, or not at all, so a sound has to [wake] it. */
    fun hear(user: Float, voice: Float, wake: () -> Unit) {
        pip.hear(user, voice)
        if (maxOf(user, voice) > 0f && pip.settled) wake()
    }

    fun drawWand(canvas: Canvas, place: OrbPlace) = pip.drawWand(pen.on(canvas), place)

    /** [spot] is where the bubble is on the screen, or null while something else moves it. */
    fun draw(
        canvas: Canvas,
        place: OrbPlace,
        now: Long,
        frames: FrameLoop,
        still: Boolean,
        spot: OrbPlace?
    ) {
        val animate = frames.enabled
        if (animate) {
            pip.advance(now, spot, rolling = !still && !frames.saving)
        } else {
            pip.jumpToMood()
        }
        pip.draw(pen.on(canvas), place)
        if (animate) pip.frameRate?.let(frames::next)
    }
}
