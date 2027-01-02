package io.jeph.apollo.assistant.orb.pip.hat

import kotlin.math.exp
import kotlin.math.hypot

/** Keeps a hat fixed to the head. Only what is soft on it leans while the head is moved. */
class HatMotion(private val fit: HatFit) {
    /** The way the hat is turned on a head that doesn't lean. */
    val turn = Turn()

    /** Which way soft parts lean, in the space of the hat. */
    val sway = Point()
    val shape = HatShape(fit.parts)

    /** It is only off the head while Pip changes hats. */
    var pose = HatPose.WORN
        private set

    /** In radians, for a propeller. */
    var spin = 0f
        private set
    val moving get() = (isSoft && swing.moving) || spinSpeed > 0f

    private val isSoft = fit.isLimp || !fit.parts.all(SoftPart::isStiff)
    private val swing = Sway()
    private val joints = fit.parts.map { List(JOINTS) { Point() } }
    private var spinSpeed = 0f

    init {
        jump(yaw = 0f, pitch = 0f)
    }

    /** Sits still on the head as if it had always been there. */
    fun jump(yaw: Float, pitch: Float) {
        swing.stop()
        spinSpeed = 0f
        pose = HatPose.WORN
        turn.point(fit, yaw, pitch)
        bend()
    }

    internal fun advance(
        yaw: Float,
        pitch: Float,
        head: HeadSpeed,
        seconds: Float,
        pose: HatPose = HatPose.WORN
    ) {
        this.pose = pose
        turn.point(fit, yaw, pitch, pose.roll)
        if (fit.spins) turnPropeller(head, seconds)
        if (!isSoft) return
        val wasMoving = swing.moving
        swing.advance(head, seconds)
        if (wasMoving || swing.moving) bend()
    }

    private fun bend() {
        sway.set(swing.x, swing.y, 0f)
        turn.undo(sway)
        fit.parts.forEachIndexed { index, part -> part.lean(sway, joints[index]) }
        shape.update(fit.box, joints, slack = if (fit.isLimp) LIMP * sway.length else 0f)
    }

    /** It only spins in the wind, because a spinning one would never let Pip rest. */
    private fun turnPropeller(head: HeadSpeed, seconds: Float) {
        val wind = hypot(head.x, head.y)
        spinSpeed = maxOf(spinSpeed, WIND_SPIN * wind.coerceAtMost(MAX_WIND))
        spinSpeed *= exp(-SPIN_FRICTION * seconds)
        if (spinSpeed < SLOW_SPIN) spinSpeed = 0f
        spin += spinSpeed * seconds
    }
}

/** No point of limp cloth moves farther than this many times the sway. */
private const val LIMP = 0.65f
private const val WIND_SPIN = 9f
private const val MAX_WIND = 3f
private const val SPIN_FRICTION = 3f
private const val SLOW_SPIN = 0.6f
