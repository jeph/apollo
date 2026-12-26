package io.jeph.apollo.assistant.orb.pip

import android.content.res.Resources
import android.graphics.Canvas
import androidx.core.graphics.withTranslation
import io.jeph.apollo.assistant.orb.BadgePlace
import io.jeph.apollo.assistant.orb.BubbleFigure
import io.jeph.apollo.assistant.orb.MUTE_DISC_SHARE
import io.jeph.apollo.assistant.orb.MuteBadge
import io.jeph.apollo.assistant.orb.ORB_BODY_RATIO
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.reach
import io.jeph.apollo.overlay.BUBBLE_DIAMETER

/**
 * A small character with a face and two hands. At an edge of the screen it is turned to the middle,
 * and in the open assistant to the user.
 */
internal class PipFigure(resources: Resources) : BubbleFigure {
    private val motion = PipMotion()
    private val muteBadge = MuteBadge(resources)
    private val painter = PipPainter(resources)

    override var mood by motion::mood
    override var edge by motion::edge
    override var live by motion::live
    override val settled by motion::settled
    override val frameRate by motion::frameRate

    /** The mute badge takes the place at the hand first. */
    override val sharingBadge
        get() = if (live?.isMuted == true) BESIDE_THE_HAND else AT_THE_HAND

    override fun hear(user: Float, voice: Float) {
        motion.userLevel = user
        motion.voiceLevel = voice
    }

    override fun settleLive() = motion.settleLive()

    override fun advance(now: Long, spot: OrbPlace?, rolling: Boolean) =
        motion.advance(now, spot, rolling)

    override fun jumpToMood() = motion.jumpToMood()

    override fun draw(canvas: Canvas, place: OrbPlace) {
        val side = place.diameter / ORB_BODY_RATIO
        canvas.withTranslation(place.centerX - side / 2, place.centerY - side / 2) {
            painter.draw(this, side, motion, live.reach)
        }
        if (motion.mute > 0f) muteBadge.draw(canvas, place.badge(), motion.mute)
    }

    private fun OrbPlace.badge(): OrbPlace {
        val dp = diameter / BUBBLE_DIAMETER
        return OrbPlace(
            centerX + AT_THE_HAND.x * (2 * motion.handed - 1) * dp,
            centerY + AT_THE_HAND.y * dp,
            2 * AT_THE_HAND.radius * dp / MUTE_DISC_SHARE
        )
    }
}

private val AT_THE_HAND = BadgePlace(x = 13.8f, y = 22f, radius = 11f)
private val BESIDE_THE_HAND = BadgePlace(x = -9f, y = 27f, radius = 11f)
