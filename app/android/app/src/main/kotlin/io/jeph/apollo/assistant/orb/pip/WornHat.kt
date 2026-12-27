package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.hat.HatFit
import io.jeph.apollo.assistant.orb.pip.hat.HatMotion
import io.jeph.apollo.assistant.orb.pip.hat.HeadPath
import io.jeph.apollo.assistant.orb.pip.hat.HeadPose
import kotlin.math.asin

/** Keeps a hat on Pip's head. */
internal class WornHat(fit: HatFit) {
    val motion = HatMotion(fit)
    private val path = HeadPath()
    private val head = HeadPose()

    /** [spot] is where Pip is on the screen, or null while something else moves it. */
    fun follow(pip: PipMotion, spot: OrbPlace?, seconds: Float) {
        path.follow(spot, seconds)
        turnHead(pip)
        motion.advance(head, seconds)
    }

    fun jump(pip: PipMotion) {
        turnHead(pip)
        motion.jump(head)
    }

    private fun turnHead(pip: PipMotion) {
        head.yaw = asin(FACE_SHIFT * pip.gazeX) - TURNED * pip.facing
        head.pitch = -asin(FACE_SHIFT * pip.gazeY)
        head.lean = pip.lean
        head.x = path.x
        // The top of the head comes down by all that the body gets flatter.
        head.y = path.y + pip.rise / PIP_SIZE - 2 * pip.squash
    }
}

/** How far a gaze moves the face on the head, between what it moves the eyes and the mouth. */
private const val FACE_SHIFT = 0.68f

/** The shader has the same. */
private const val TURNED = 0.34f
