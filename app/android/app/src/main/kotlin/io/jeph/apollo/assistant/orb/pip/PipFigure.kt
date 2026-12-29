package io.jeph.apollo.assistant.orb.pip

import android.content.res.Resources
import android.graphics.Canvas
import androidx.core.graphics.withTranslation
import io.jeph.apollo.assistant.orb.BadgePlace
import io.jeph.apollo.assistant.orb.Bedtime
import io.jeph.apollo.assistant.orb.BubbleFigure
import io.jeph.apollo.assistant.orb.MuteBadge
import io.jeph.apollo.assistant.orb.ORB_BODY_RATIO
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.at
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.assistant.orb.reach

/**
 * A small character with a face and two hands. At an edge of the screen it is turned to the middle,
 * and in the open assistant to the user. It can wear a hat.
 */
internal class PipFigure(private val resources: Resources, hat: PipHat?) : BubbleFigure {
    private val motion = PipMotion(hat = hat?.fit)
    private val muteBadge = MuteBadge(resources)
    private var hat = hat
    private var painter = PipPainter(resources, hat)
    private val stars by lazy(::HatStars)

    override var mood by motion::mood
    override var edge by motion::edge
    override var live by motion::live
    override val settled by motion::settled
    override val frameRate by motion::frameRate
    override val isPerforming by motion::isPerforming
    override val isChangingHats get() = motion.idle.hatChange.isPlaying

    override fun hear(user: Float, voice: Float) {
        motion.userLevel = user
        motion.voiceLevel = voice
    }

    override fun sleepAt(bedtime: Bedtime) {
        motion.idle.bedtime = bedtime
    }

    override fun wear(hat: PipHat?) {
        this.hat = hat
        painter = PipPainter(resources, hat)
        motion.hat = hat?.fit?.let(::WornHat)
    }

    override fun showHatChange(from: PipHat?): Boolean {
        if (!motion.changeHats(from?.fit)) return false
        painter = PipPainter(resources, hat, from)
        return true
    }

    override fun touch() {
        motion.isTouched = true
    }

    override fun settleLive() = motion.settleLive()

    override fun advance(now: Long, spot: OrbPlace?, rolling: Boolean) =
        motion.advance(now, spot, rolling)

    override fun jumpToMood() = motion.jumpToMood()

    override fun draw(canvas: Canvas, place: OrbPlace) {
        val side = place.diameter / ORB_BODY_RATIO
        motion.idle.hatChange.stars?.let { stars.draw(canvas, place, it) }
        canvas.withTranslation(place.centerX - side / 2, place.centerY - side / 2) {
            painter.draw(this, side, motion, live.reach)
        }
        if (motion.mute > 0f) {
            val sign = place.at(AT_THE_HAND, 2 * motion.handed - 1)
            muteBadge.drawSign(canvas, sign, motion.mute)
        }
    }
}

private val AT_THE_HAND = BadgePlace(x = 13.8f, y = 22f, radius = 11f)
