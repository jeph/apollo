package io.jeph.apollo.assistant.orb

import android.content.res.Resources
import android.graphics.Canvas
import androidx.core.graphics.withTranslation

/** A drop of liquid colour. */
internal class ClassicFigure(resources: Resources) : BubbleFigure {
    private val motion = OrbMotion()
    private val muteBadge = MuteBadge(resources)
    private val painter = OrbPainter(resources)

    override var mood by motion::mood
    override var edge: OrbEdge? = null
        set(value) {
            field = value
            // In the open assistant it looks as it did at the edge.
            if (value != null) motion.mirrored = value == OrbEdge.RIGHT
        }
    override var live: BubbleLook? = null
        set(value) {
            field = value
            motion.droplet.working = value?.isHermesWorking == true
            motion.onHold = value?.isOnHold == true
            motion.muted = value?.isMuted == true && !motion.onHold
            motion.lit = value?.lit == true
            if (value?.look == LiveLook.RESULT_NEXT) motion.droplet.land()
        }
    override val settled by motion::settled
    override val frameRate by motion::frameRate

    /** The mute sign takes the lower place first. */
    override val sharingBadge get() = if (motion.muted) UPPER_PLACE else LOWER_PLACE

    override fun hear(user: Float, voice: Float) {
        motion.userLevel = user
        motion.voiceLevel = voice
    }

    override fun settleLive() = motion.settleLive()

    override fun advance(now: Long, spot: OrbPlace?, rolling: Boolean) {
        motion.rolling = rolling
        motion.advance(now, spot)
    }

    override fun jumpToMood() = motion.jumpToMood()

    override fun draw(canvas: Canvas, place: OrbPlace) {
        val side = place.diameter / ORB_BODY_RATIO
        canvas.withTranslation(place.centerX - side / 2, place.centerY - side / 2) {
            painter.draw(this, side, motion, live.reach)
        }
        if (motion.grey > 0f) muteBadge.draw(canvas, place, motion.grey)
        if (motion.muteSign > 0f) {
            muteBadge.drawSign(canvas, place.at(LOWER_PLACE, -motion.facing), motion.muteSign)
        }
    }
}

private val LOWER_PLACE = BadgePlace(x = -22f, y = 22f, radius = 14f)
private val UPPER_PLACE = BadgePlace(x = -22f, y = -22f, radius = 14f)
