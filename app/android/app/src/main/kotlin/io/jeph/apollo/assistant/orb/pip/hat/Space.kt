package io.jeph.apollo.assistant.orb.pip.hat

import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/** A place or a way in space, with y pointing up and z to the user. */
internal class Point(var x: Float = 0f, var y: Float = 0f, var z: Float = 0f) {
    val length get() = length(x, y, z)

    fun set(x: Float, y: Float, z: Float) {
        this.x = x
        this.y = y
        this.z = z
    }

    fun set(other: Point) = set(other.x, other.y, other.z)

    fun add(other: Point, times: Float = 1f) =
        set(x + other.x * times, y + other.y * times, z + other.z * times)

    fun scale(by: Float) = set(x * by, y * by, z * by)

    fun distanceTo(other: Point) = length(x - other.x, y - other.y, z - other.z)
}

/** Turns one after the other, the last one first. Angles are in radians. */
internal class Turn {
    /** The matrix, column by column. */
    val columns = FloatArray(CELLS)

    init {
        reset()
    }

    fun reset() {
        columns.fill(0f)
        for (axis in 0 until AXES) columns[axis * (AXES + 1)] = 1f
    }

    fun aroundX(angle: Float) = mix(from = 1, to = 2, angle)

    fun aroundY(angle: Float) = mix(from = 2, to = 0, angle)

    fun aroundZ(angle: Float) = mix(from = 0, to = 1, angle)

    private fun mix(from: Int, to: Int, angle: Float) {
        val c = cos(angle)
        val s = sin(angle)
        for (row in 0 until AXES) {
            val a = columns[from * AXES + row]
            val b = columns[to * AXES + row]
            columns[from * AXES + row] = a * c + b * s
            columns[to * AXES + row] = b * c - a * s
        }
    }

    fun apply(point: Point) = point.set(row(0, point), row(1, point), row(2, point))

    fun undo(point: Point) = point.set(column(0, point), column(1, point), column(2, point))

    private fun row(row: Int, point: Point) =
        columns[row] * point.x + columns[AXES + row] * point.y + columns[2 * AXES + row] * point.z

    private fun column(column: Int, point: Point) = columns[column * AXES] * point.x +
        columns[column * AXES + 1] * point.y +
        columns[column * AXES + 2] * point.z
}

internal fun length(x: Float, y: Float, z: Float) = sqrt(x * x + y * y + z * z)

internal const val AXES = 3
private const val CELLS = AXES * AXES
