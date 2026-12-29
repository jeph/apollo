package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.hat.HatFit
import io.jeph.apollo.assistant.orb.pip.hat.HatMotion
import io.jeph.apollo.assistant.orb.pip.hat.HatPose
import io.jeph.apollo.assistant.orb.pip.hat.HeadSpeed
import kotlin.math.asin

/** Keeps a hat on Pip's head. */
internal class WornHat(val fit: HatFit) {
    val motion = HatMotion(fit)
    private val speed = HeadSpeed()
    private var pose: HatPose? = HatPose.WORN
    val isShown get() = pose != null

    /**
     * [spot] is where Pip is on the screen, or null while something else moves it. The hat is in
     * this [pose] as at the right edge of the screen, or isn't there.
     */
    fun follow(pip: PipMotion, spot: OrbPlace?, seconds: Float, pose: HatPose?) {
        val from = this.pose
        this.pose = pose?.mirrored(pip.inward)?.trailing(pip.lagX, pip.lagY)
        val to = this.pose ?: return
        speed.follow(spot, seconds)
        if (from != null && seconds > 0f) {
            speed.add(
                x = (to.x - from.x) / seconds + TWIST * pip.inward * pip.idle.hatChange.spinSpeed,
                y = (to.y + RISING * to.tall - from.y - RISING * from.tall) / seconds
            )
        }
        motion.advance(pip.yaw, pip.pitch, speed, seconds, to)
    }

    fun jump(pip: PipMotion) {
        pose = HatPose.WORN
        motion.jump(pip.yaw, pip.pitch)
    }

    private val PipMotion.yaw get() = asin(FACE_SHIFT * gazeX) - TURNED * facing - spin
    private val PipMotion.pitch get() = -asin(FACE_SHIFT * gazeY)
}

/** How far a gaze moves the face on the head, between what it moves the eyes and the mouth. */
private const val FACE_SHIFT = 0.68f

/** How far something soft is from the middle of a head that turns around. */
private const val TWIST = 0.3f

/** How much higher something soft on a hat gets for how much taller the hat gets. */
private const val RISING = 0.6f

/** The shader has the same. */
private const val TURNED = 0.34f
