package io.jeph.apollo.assistant.orb

import android.content.res.Resources
import android.graphics.Canvas
import androidx.core.graphics.withTranslation
import io.jeph.apollo.overlay.DOCK_REACH
import io.jeph.apollo.overlay.FrameLoop

internal const val ORB_BODY_RATIO = 0.6f

/** A bubble's diameter where the canvas around it reaches from -1 to 1. */
internal const val BODY_REACH = 2 * ORB_BODY_RATIO

internal class AssistantOrb(resources: Resources) {
    private val motion = OrbMotion()
    private val muteBadge = MuteBadge(resources)
    private val painter = OrbPainter(resources)

    var mirrored by motion::mirrored
    var live: BubbleLook? = null
        set(value) {
            field = value
            motion.droplet.working = value?.isHermesWorking == true
            motion.muted = value?.look == LiveLook.MUTED
            motion.lit = value?.look?.lit == true
            if (value?.look == LiveLook.RESULT_NEXT) motion.droplet.land()
        }
    var mood
        get() = motion.mood
        set(value) {
            if (motion.mood != value) motion.mood = value
        }

    fun settleLive() = motion.settleLive()

    /** A silent bubble hardly moves, or not at all, so a sound has to [wake] it. */
    fun hear(user: Float, voice: Float, wake: () -> Unit) {
        motion.userLevel = user
        motion.voiceLevel = voice
        if (maxOf(user, voice) > 0f && motion.settled) wake()
    }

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
        motion.rolling = !still && !frames.saving
        if (animate) motion.advance(now, spot) else motion.jumpToMood()
        val side = place.diameter / ORB_BODY_RATIO
        canvas.withTranslation(place.centerX - side / 2, place.centerY - side / 2) {
            painter.draw(this, side, motion, if (live == null) DOCK_REACH else LIVE_REACH)
        }
        if (motion.grey > 0f) muteBadge.draw(canvas, place, motion.grey)
        if (animate) motion.frameRate?.let(frames::pace)
    }
}
