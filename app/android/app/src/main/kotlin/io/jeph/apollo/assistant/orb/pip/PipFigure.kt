package io.jeph.apollo.assistant.orb.pip

import android.content.res.Resources
import android.graphics.Canvas
import androidx.core.graphics.withTranslation
import io.jeph.apollo.assistant.orb.Bedtime
import io.jeph.apollo.assistant.orb.MuteBadge
import io.jeph.apollo.assistant.orb.ORB_BODY_RATIO
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.assistant.orb.reach
import io.jeph.apollo.drawing.CanvasPen
import io.jeph.apollo.drawing.CanvasStudio
import io.jeph.apollo.overlay.BUBBLE_DIAMETER

/**
 * A small character with a face and two hands. At an edge of the screen it is turned to the middle,
 * and in the open assistant to the user. It can wear a hat.
 */
internal class PipFigure(
    private val resources: Resources,
    hat: PipHat?,
    private val motion: PipMotion = PipMotion(hat = hat?.fit)
) {
    private val pen = CanvasPen()
    private val muteBadge by lazy { MuteBadge(CanvasStudio) }
    private var hat = hat
    private var painter = PipPainter(resources, hat)
    private val stars by lazy { HatStars(CanvasStudio) }
    private val wandPainter by lazy { WandPainter(CanvasStudio) }
    val wand by motion::wand

    var mood by motion::mood

    /** Null in the open assistant, away from the edges. */
    var edge by motion::edge

    /** Null outside a Live call. */
    var live by motion::live

    /** It hardly moves, or not at all, so a sound has to wake it. */
    val settled by motion::settled

    /** Frames per second, or null once it stands still. */
    val frameRate by motion::frameRate

    /** Another hat would spoil what it does. */
    val isPerforming by motion::isPerforming
    val isReadyForHat by motion::isReadyForHat
    val isChangingHats get() = motion.idle.hatChange.isPlaying
    val pop get() = motion.idle.pop

    /** How loud both sides of the call are, from 0 to 1. */
    fun hear(user: Float, voice: Float) {
        motion.userLevel = user
        motion.voiceLevel = voice
    }

    fun sleepAt(bedtime: Bedtime) {
        motion.idle.bedtime = bedtime
    }

    fun wear(hat: PipHat?) {
        this.hat = hat
        painter = PipPainter(resources, hat)
        motion.hat = hat?.fit?.let(::WornHat)
    }

    /**
     * Shows how it changed [from] another hat to the one that it wears by now. Returns whether it
     * does, because it doesn't while it sleeps or anything goes on.
     */
    fun showHatChange(from: PipHat?): Boolean {
        if (!motion.changeHats(from?.fit)) return false
        painter = PipPainter(resources, hat, from)
        return true
    }

    fun getReadyForHat() = motion.getReadyForHat()

    /** The user touched it, even if that doesn't move it. */
    fun touch() {
        motion.isTouched = true
    }

    /** Leaves nothing of a Live look behind for when the bubble is next drawn. */
    fun settleLive() = motion.settleLive()

    /**
     * [spot] is where the bubble is on the screen, or null while something else moves it. It only
     * moves by itself at rest while it is [rolling].
     */
    fun advance(now: Long, spot: OrbPlace?, rolling: Boolean) = motion.advance(now, spot, rolling)

    /** Shows everything at once, without a transition. */
    fun jumpToMood() = motion.jumpToMood()

    /** The wand reaches out of the square that the rest of Pip is in. */
    fun drawWand(canvas: Canvas, place: OrbPlace) {
        pen.canvas = canvas
        wandPainter.draw(pen, place, motion)
    }

    /** [seat] is where it is at its usual size. */
    fun draw(canvas: Canvas, seat: OrbPlace) {
        pen.canvas = canvas
        val place =
            if (pop.isPlaying) seat.copy(diameter = seat.diameter * pop.size) else seat
        val side = place.diameter / ORB_BODY_RATIO
        motion.idle.hatChange.stars?.let { stars.draw(pen, place, it) }
        canvas.withTranslation(place.centerX - side / 2, place.centerY - side / 2) {
            painter.draw(this, side, motion, live.reach)
        }
        if (motion.mute > 0f) {
            val sign = place.at(AT_THE_HAND, 2 * motion.handed - 1)
            muteBadge.draw(pen, sign, motion.mute)
        }
    }
}

/** In dp from the centre of the bubble, with x pointing to the edge of the screen and y down. */
private data class BadgePlace(val x: Float, val y: Float, val radius: Float)

/** Where a [badge] is on this bubble. [side] is 1 at the right edge of the screen, -1 at the left. */
private fun OrbPlace.at(badge: BadgePlace, side: Float): OrbPlace {
    val dp = diameter / BUBBLE_DIAMETER
    return OrbPlace(
        centerX + badge.x * side * dp,
        centerY + badge.y * dp,
        2 * badge.radius * dp
    )
}

private val AT_THE_HAND = BadgePlace(x = 13.8f, y = 22f, radius = 11f)
