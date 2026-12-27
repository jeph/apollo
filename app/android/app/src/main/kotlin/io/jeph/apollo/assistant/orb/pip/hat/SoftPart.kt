package io.jeph.apollo.assistant.orb.pip.hat

import kotlin.math.hypot

/**
 * A part of a hat that swings, such as the tip of a nightcap. It runs along [joints], of which the
 * first [sewn] ones are fixed to the hat. Where all of them are, it is stiff and only has a shape.
 */
internal class SoftPart(
    val joints: List<Point>,
    val sewn: Int,
    /** How far it leans, next to a nightcap. */
    val give: Float = 1f,
    /** From 0 at its start to 1 at its end. */
    val thickness: (along: Float) -> Float,
    /** The radius of what hangs at its end. */
    val tip: Float = 0f,
    /** How much thinner it is to the sides and from front to back. */
    val flatX: Float = 1f,
    val flatZ: Float = 1f,
    /** A tassel hangs down from the hat, this far from its middle at a height. */
    val hangsBeside: ((height: Float) -> Float)? = null
) {
    private val ways = joints.zipWithNext { a, b -> Point(b.x - a.x, b.y - a.y, b.z - a.z) }
    private val reaches = joints.map { minOf(it.length, HEAD) }
    private val way = Point()
    val isStiff get() = sewn == JOINTS

    init {
        require(joints.size == JOINTS)
    }

    /**
     * Puts its joints into [into] while it leans with [sway]. All of it bends in one curve and
     * keeps its length, more so the farther it is from where it is sewn on.
     */
    fun lean(sway: Point, into: List<Point>) {
        for (index in 0 until sewn) into[index].set(joints[index])
        for (index in sewn until JOINTS) {
            val rest = ways[index - 1]
            val far = (index - sewn + 1f) / (JOINTS - sewn)
            way.set(rest)
            way.add(sway, times = give * far * rest.length)
            way.scale(rest.length / way.length)
            into[index].set(into[index - 1])
            into[index].add(way)
            into[index].stayOutside(index)
        }
    }

    private fun Point.stayOutside(index: Int) {
        val beside = hangsBeside
        if (beside == null) {
            val short = reaches[index] / length
            if (short > 1) scale(short)
            return
        }
        val short = beside(y) / hypot(x, z)
        if (short > 1) set(x * short, y, z * short)
    }

    fun mirrored() = SoftPart(
        joints.map { Point(-it.x, it.y, it.z) },
        sewn,
        give,
        thickness,
        tip,
        flatX,
        flatZ,
        hangsBeside
    )
}

internal const val JOINTS = 7

/** In its radii, with some room for the thickness of the cloth. */
private const val HEAD = 1.16f
