package io.jeph.apollo.assistant.orb.pip.hat

import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.sqrt

/** Moves a hat with the head, but a little behind it, and lets what is soft on it swing. */
internal class HatMotion(private val fit: HatFit) {
    /** The way the hat is turned on a head that doesn't lean. The shader leans both. */
    val turn = Turn()
    val lift get() = place.lift

    /** How far something soft at the top trails behind, in the space of the hat. */
    val lag = Point()
    val shape = RopeShape(fit.parts)

    /** In radians, for a propeller. */
    var spin = 0f
        private set

    /** In radians, for a halo that floats. */
    var clock = 0f
        private set

    /** It still swings, and not only because Pip breathes. */
    val moving
        get() = thrown > 0f ||
            slips.any { abs(it.speed) > SLOW_TURN } ||
            top.speed.distanceTo(headSpeed) > SLOW ||
            (fit.spins && spinSpeed > 0f) ||
            ropes.any { it.speed(of = headSpeed) > SLOW }

    private val place = HatPlace()
    private val ropes = fit.parts.map { Rope(it, place) }
    private val shownJoints = ropes.map { List(JOINTS) { Point() } }
    private val yaw = Slip()
    private val pitch = Slip()
    private val lean = Slip()
    private val slips = listOf(yaw, pitch, lean)
    private val top = Trail(fit.spring)
    private val from = HeadPose()
    private val now = HeadPose()
    private val headSpeed = Point()

    /** The way cloth falls while the hat is upright, in its own space. */
    private val restDown = Point(y = -1f).also {
        Turn().apply {
            aroundX(fit.forward)
            aroundZ(fit.aside)
        }.undo(it)
    }
    private val down = Point()
    private var started = false
    private var climb = 0f
    private var thrown = 0f
    private var fall = 0f
    private var spinSpeed = 0f

    /** Sits still on the head as if it had always been there. */
    fun jump(pose: HeadPose) {
        started = true
        from.set(pose)
        now.set(pose)
        yaw.jump(pose.yaw)
        pitch.jump(pose.pitch)
        lean.jump(pose.lean)
        climb = 0f
        thrown = 0f
        fall = 0f
        spinSpeed = 0f
        headSpeed.set(0f, 0f, 0f)
        sit()
        top.jump(crown())
        ropes.forEach(Rope::jump)
        // A tassel falls to where it hangs.
        repeat(HANG_STEPS) { swing(STEP_SECONDS) }
        show()
    }

    fun advance(pose: HeadPose, seconds: Float) {
        if (!started) return jump(pose)
        if (seconds <= 0f) return
        val steps = ceil(seconds / STEP_SECONDS).toInt()
        val step = seconds / steps
        headSpeed.set((pose.x - from.x) / seconds, (pose.y - from.y) / seconds, 0f)
        repeat(steps) {
            now.between(from, pose, (it + 1f) / steps)
            yaw.advance(now.yaw, step)
            pitch.advance(now.pitch, step)
            lean.advance(now.lean, step)
            bounce(step)
            sit()
            top.advance(crown(), step)
            swing(step)
            turnPropeller(step)
        }
        clock += FLOATING * seconds
        from.set(pose)
        show()
    }

    /** The head can throw the hat up, and it falls back on it. */
    private fun bounce(seconds: Float) {
        val push = (headSpeed.y - climb) * (HOLD + fit.loose / 2).coerceAtMost(1f)
        climb = headSpeed.y
        fall -= HAT_GRAVITY * seconds + push
        thrown = (thrown + fall * seconds).coerceAtMost(MAX_LIFT)
        if (thrown > 0f) return
        thrown = 0f
        fall = if (fall < -HARD_LANDING) -REBOUND * fall else 0f
    }

    private fun sit() {
        val offYaw = (yaw.at - now.yaw) * fit.loose
        val offPitch = (pitch.at - now.pitch) * fit.loose
        val offLean = (lean.at - now.lean) * fit.loose
        turn.turnTo(now.yaw + offYaw, now.pitch + offPitch, offLean)
        place.turn.turnTo(now.yaw + offYaw, now.pitch + offPitch, now.lean + offLean)
        place.head.set(now.x, now.y, 0f)
        place.lift = thrown * (fit.loose * LOOSE_LIFT).coerceAtMost(1f)
    }

    private fun Turn.turnTo(yaw: Float, pitch: Float, lean: Float) {
        reset()
        aroundZ(lean)
        aroundY(yaw)
        aroundX(pitch + fit.forward)
        aroundZ(fit.aside)
    }

    private val crown = Point()

    private fun crown() = crown.also {
        it.set(0f, CROWN, 0f)
        place.out(it)
    }

    private fun swing(seconds: Float) {
        down.set(restDown)
        place.turn.apply(down)
        down.set(-down.x, -1f - down.y, -down.z)
        for (rope in ropes) rope.advance(down, seconds)
    }

    /** It only spins in the wind, because a spinning one would never let Pip rest. */
    private fun turnPropeller(seconds: Float) {
        val wind = slips.maxOf { abs(it.speed) } + headSpeed.length
        if (wind > SLOW) spinSpeed = maxOf(spinSpeed, WIND_SPIN * wind.coerceAtMost(MAX_WIND))
        spinSpeed *= exp(-SPIN_FRICTION * seconds)
        if (spinSpeed < SLOW_SPIN) spinSpeed = 0f
        spin += spinSpeed * seconds
    }

    private fun show() {
        lag.set(top.at)
        lag.add(crown(), times = -1f)
        place.turn.undo(lag)
        val far = lag.length
        if (far > MAX_LAG) lag.scale(MAX_LAG / far)
        ropes.forEachIndexed { index, rope ->
            shownJoints[index].forEachIndexed { at, shown ->
                shown.set(rope.joints[at])
                place.back(shown)
            }
        }
        shape.update(fit.box, shownJoints, slack = FLAP * lag.length)
    }

    /** An angle that follows the one of the head. */
    private class Slip {
        var at = 0f
            private set
        var speed = 0f
            private set

        fun jump(to: Float) {
            at = to
            speed = 0f
        }

        fun advance(to: Float, seconds: Float) {
            speed += (GRIP * (to - at) - GRIP_FRICTION * speed) * seconds
            at += speed * seconds
        }
    }

    /** A place that follows the top of the hat on a spring. */
    private class Trail(private val spring: Float) {
        private val friction = TRAIL_FRICTION * sqrt(spring)
        val at = Point()
        val speed = Point()

        fun jump(to: Point) {
            at.set(to)
            speed.set(0f, 0f, 0f)
        }

        fun advance(to: Point, seconds: Float) {
            val pull = spring * seconds
            speed.scale(1 - friction * seconds)
            speed.add(to, pull)
            speed.add(at, -pull)
            at.add(speed, seconds)
        }
    }
}

private const val STEP_SECONDS = 0.005f
private const val HANG_STEPS = 200

// Distances are in radii of the head.
private const val CROWN = 1.3f
private const val GRIP = 420f
private const val GRIP_FRICTION = 22.5f
private const val TRAIL_FRICTION = 0.55f
private const val MAX_LAG = 0.3f

/** No point of a hat moves farther than this many times what its top trails behind. */
private const val FLAP = 2.3f
private const val HAT_GRAVITY = 1.1f * GRAVITY
private const val HOLD = 0.55f
private const val LOOSE_LIFT = 1.7f
private const val MAX_LIFT = 0.32f
private const val HARD_LANDING = 0.5f
private const val REBOUND = 0.3f
private const val SLOW = 0.12f
private const val SLOW_TURN = 0.05f
private const val FLOATING = 1.8f
private const val WIND_SPIN = 9f
private const val MAX_WIND = 3f
private const val SPIN_FRICTION = 1.4f
private const val SLOW_SPIN = 0.6f
