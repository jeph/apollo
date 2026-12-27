package io.jeph.apollo.assistant.orb.pip.hat

/**
 * The soft [parts] of a hat as the shader needs them: a smooth curve through the joints of each,
 * and a box around the whole hat. All of it is in the space of the hat.
 */
internal class HatShape(private val parts: List<SoftPart>) {
    private val thickness = parts.map { part ->
        FloatArray(KNOTS) { part.thickness(it / (KNOTS - 1f)) }
    }

    /** Place and thickness of every knot. */
    val knots = FloatArray(KNOT_VALUES)

    /** The way to the next knot, and 1 / its length squared. */
    val ways = FloatArray(KNOT_VALUES)

    /** A ball around each half of every part. */
    val halves = FloatArray(MAX_PARTS * 2 * CELL)
    val low = FloatArray(AXES)
    val high = FloatArray(AXES)

    fun update(box: HatBox, bent: List<List<Point>>, slack: Float) {
        box.axes.forEachIndexed { axis, range ->
            low[axis] = range.start
            high[axis] = range.endInclusive
        }
        bent.forEachIndexed { index, joints ->
            curve(index, joints)
            connect(index)
            val start = index * KNOTS
            surround(index * 2, start..start + KNOTS / 2)
            surround(index * 2 + 1, start + KNOTS / 2 until start + KNOTS)
        }
        for (axis in 0 until AXES) {
            low[axis] -= slack
            high[axis] += slack
        }
    }

    /** Puts the knots at equal steps on a curve through all [joints]. */
    private fun curve(index: Int, joints: List<Point>) {
        for (knot in 0 until KNOTS) {
            val along = knot * (JOINTS - 1f) / (KNOTS - 1)
            val at = along.toInt().coerceAtMost(JOINTS - 2)
            val share = along - at
            val start = joints[at]
            val end = joints[at + 1]
            val before = joints.getOrElse(at - 1) { start }
            val after = joints.getOrElse(at + 2) { end }
            put(
                index,
                knot,
                between(before.x, start.x, end.x, after.x, share),
                between(before.y, start.y, end.y, after.y, share),
                between(before.z, start.z, end.z, after.z, share)
            )
        }
    }

    private fun put(index: Int, knot: Int, x: Float, y: Float, z: Float) {
        val part = parts[index]
        val radius = thickness[index][knot]
        val at = (index * KNOTS + knot) * CELL
        // The shader works in a space where flat parts are round.
        knots[at] = x * part.flatX
        knots[at + 1] = y
        knots[at + 2] = z * part.flatZ
        knots[at + RADIUS] = radius
        val room = if (knot == KNOTS - 1) maxOf(radius, part.tip) else radius
        widen(0, x, room / part.flatX)
        widen(1, y, room)
        widen(2, z, room / part.flatZ)
    }

    private fun widen(axis: Int, at: Float, by: Float) {
        low[axis] = minOf(low[axis], at - by - MARGIN)
        high[axis] = maxOf(high[axis], at + by + MARGIN)
    }

    private fun connect(index: Int) {
        for (knot in 0 until KNOTS - 1) {
            val at = (index * KNOTS + knot) * CELL
            var squared = 0f
            for (axis in at until at + AXES) {
                ways[axis] = knots[axis + CELL] - knots[axis]
                squared += ways[axis] * ways[axis]
            }
            ways[at + RADIUS] = 1 / squared.coerceAtLeast(TINY)
        }
    }

    private fun surround(half: Int, range: IntRange) {
        val at = half * CELL
        for (axis in 0 until AXES) {
            var least = Float.MAX_VALUE
            var most = -Float.MAX_VALUE
            forEachIn(range) {
                least = minOf(least, knots[it + axis])
                most = maxOf(most, knots[it + axis])
            }
            halves[at + axis] = (least + most) / 2
        }
        var radius = 0f
        forEachIn(range) {
            val x = knots[it] - halves[at]
            val y = knots[it + 1] - halves[at + 1]
            val z = knots[it + 2] - halves[at + 2]
            radius = maxOf(radius, length(x, y, z) + knots[it + RADIUS])
        }
        halves[at + RADIUS] = radius
    }

    private inline fun forEachIn(range: IntRange, action: (at: Int) -> Unit) {
        for (knot in range) action(knot * CELL)
    }
}

/** A point on the smooth curve (Catmull-Rom) from [start] to [end]. */
private fun between(before: Float, start: Float, end: Float, after: Float, share: Float): Float {
    val leave = (end - before) / 2
    val arrive = (after - start) / 2
    val way = end - start
    val rest = 1 - share
    return start + share * (way + rest * (rest * (leave - way) - share * (arrive - way)))
}

private const val KNOTS = 9
private const val MAX_PARTS = 3
private const val CELL = 4
private const val RADIUS = 3
internal const val KNOT_VALUES = MAX_PARTS * KNOTS * CELL
private const val MARGIN = 0.03f
private const val TINY = 0.00001f
