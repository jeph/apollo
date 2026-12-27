package io.jeph.apollo.assistant.orb.pip.hat

import kotlin.math.hypot
import kotlin.math.sqrt

/** Where a hat is in space. */
internal class HatPlace {
    val head = Point()
    val turn = Turn()

    /** How far the head threw it up. */
    var lift = 0f

    /** From the space of the hat into the one around it. */
    fun out(point: Point) {
        point.y += lift
        turn.apply(point)
        point.add(head)
    }

    fun back(point: Point) {
        point.add(head, times = -1f)
        turn.undo(point)
        point.y -= lift
    }
}

/** Lets a [part] of a hat swing. */
internal class Rope(private val part: SoftPart, private val hat: HatPlace) {
    val joints = List(JOINTS) { Point() }
    private val before = List(JOINTS) { Point() }
    private val speeds = List(JOINTS) { Point() }
    private val homes = List(JOINTS) { Point() }
    private val lengths = part.joints.zipWithNext { a, b -> a.distanceTo(b) }
    private val spans = part.joints.zip(part.joints.drop(2)) { a, b -> STRAIGHT * a.distanceTo(b) }
    private val reaches = part.joints.map { minOf(it.length, HEAD) }
    private val way = Point()
    private val rounds = if (part.hangsBeside == null) CLOTH_ROUNDS else TASSEL_ROUNDS

    /** How fast its end moves, compared with a head that moves at the speed [of]. */
    fun speed(of: Point) = if (part.sewn == JOINTS) 0f else speeds.last().distanceTo(of)

    fun jump() {
        goHome()
        joints.forEachIndexed { index, joint ->
            joint.set(homes[index])
            speeds[index].set(0f, 0f, 0f)
        }
    }

    private fun goHome() = homes.forEachIndexed { index, home ->
        home.set(part.joints[index])
        hat.out(home)
    }

    /** [down] is the way that cloth falls on the turned hat, which is nowhere on an upright one. */
    fun advance(down: Point, seconds: Float) {
        goHome()
        for (index in 0 until part.sewn) joints[index].set(homes[index])
        val fallsBy = if (part.hangsBeside == null) down else STRAIGHT_DOWN
        for (index in part.sewn until JOINTS) fall(index, fallsBy, seconds)
        repeat(rounds) {
            for (index in part.sewn until JOINTS) hold(index)
        }
        for (index in part.sewn until JOINTS) {
            speeds[index].set(joints[index])
            speeds[index].add(before[index], times = -1f)
            speeds[index].scale(1 / seconds)
        }
    }

    private fun fall(index: Int, down: Point, seconds: Float) {
        val slack = (index - part.sewn + 1f) / (JOINTS - part.sewn)
        val pull = part.stiffness * (STIFF_START - (STIFF_START - 1) * slack)
        val friction = AIR + SPRING_FRICTION * sqrt(pull)
        val joint = joints[index]
        val speed = speeds[index]
        way.set(homes[index])
        way.add(joint, times = -1f)
        speed.scale(1 - friction * seconds)
        speed.add(way, pull * seconds)
        speed.add(down, GRAVITY * seconds)
        before[index].set(joint)
        joint.add(speed, seconds)
    }

    /** Keeps a joint at its distance from the one before, and out of the hat and the head. */
    private fun hold(index: Int) {
        val joint = joints[index]
        val previous = joints[index - 1]
        way.set(joint)
        way.add(previous, times = -1f)
        val stretch = 1 - lengths[index - 1] / way.length
        // The last sewn joint doesn't give way.
        val share = if (index == part.sewn) 1f else HALF
        joint.add(way, -stretch * share)
        previous.add(way, stretch * (1 - share))
        val beside = part.hangsBeside
        if (beside != null) return hangBeside(joint, beside)
        if (index > 1) unfold(joint, joints[index - 2], spans[index - 2])
        slideOverHead(joint, reaches[index])
    }

    private fun hangBeside(joint: Point, beside: (Float) -> Float) {
        hat.back(joint)
        val far = hypot(joint.x, joint.z)
        val least = beside(joint.y)
        if (far < least) {
            joint.x *= least / far
            joint.z *= least / far
        }
        hat.out(joint)
    }

    /** Cloth bends in a curve and doesn't fold up. */
    private fun unfold(joint: Point, start: Point, span: Float) {
        way.set(joint)
        way.add(start, times = -1f)
        val short = span / way.length
        if (short > 1) joint.add(way, short - 1)
    }

    private fun slideOverHead(joint: Point, reach: Float) {
        way.set(joint)
        way.add(hat.head, times = -1f)
        val far = way.length
        if (far < reach) joint.add(way, reach / far - 1)
    }
}

private val STRAIGHT_DOWN = Point(y = -1f)

// In radii of the head and seconds.
internal const val GRAVITY = 9f
private const val AIR = 2.2f
private const val SPRING_FRICTION = 0.35f

/** How much harder than its end the start of a soft part is pulled into its shape. */
private const val STIFF_START = 2.4f
private const val STRAIGHT = 0.94f
private const val HEAD = 1.16f
private const val HALF = 0.5f
private const val CLOTH_ROUNDS = 6
private const val TASSEL_ROUNDS = 14
