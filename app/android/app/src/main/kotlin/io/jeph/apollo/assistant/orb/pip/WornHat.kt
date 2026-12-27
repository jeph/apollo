package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.hat.HatFit
import io.jeph.apollo.assistant.orb.pip.hat.HatMotion
import io.jeph.apollo.assistant.orb.pip.hat.HeadSpeed
import kotlin.math.asin

/** Keeps a hat on Pip's head. */
internal class WornHat(fit: HatFit) {
    val motion = HatMotion(fit)
    private val speed = HeadSpeed()

    /** [spot] is where Pip is on the screen, or null while something else moves it. */
    fun follow(pip: PipMotion, spot: OrbPlace?, seconds: Float) {
        speed.follow(spot, seconds)
        motion.advance(pip.yaw, pip.pitch, speed, seconds)
    }

    fun jump(pip: PipMotion) = motion.jump(pip.yaw, pip.pitch)

    private val PipMotion.yaw get() = asin(FACE_SHIFT * gazeX) - TURNED * facing
    private val PipMotion.pitch get() = -asin(FACE_SHIFT * gazeY)
}

/** How far a gaze moves the face on the head, between what it moves the eyes and the mouth. */
private const val FACE_SHIFT = 0.68f

/** The shader has the same. */
private const val TURNED = 0.34f
