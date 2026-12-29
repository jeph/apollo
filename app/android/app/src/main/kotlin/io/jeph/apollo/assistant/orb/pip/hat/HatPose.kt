package io.jeph.apollo.assistant.orb.pip.hat

/** How far a hat is from where it is worn, in radii of the head, and how it is stretched there. */
internal data class HatPose(
    val x: Float = 0f,
    val y: Float = 0f,
    val z: Float = 0f,
    /** To the left, in radians. */
    val roll: Float = 0f,
    val size: Float = 1f,
    val wide: Float = 1f,
    /** Only for what is above the [pivot], as flaps and beards would slide over the face. */
    val tall: Float = 1f
) {
    /** A squashed hat still covers the top of the head. */
    val pivot get() = if (tall > 1f) BRIM else CROWN

    fun mirrored(side: Float) =
        if (side == 1f || this === WORN) this else copy(x = x * side, roll = roll * side)

    /** Nothing but the air holds a hat that is thrown, so it stays behind when Pip is moved. */
    fun trailing(lagX: Float, lagY: Float): HatPose {
        val loose = LOOSE * y.coerceIn(0f, 1f)
        return if (loose == 0f) this else copy(x = x + loose * lagX, y = y + loose * lagY)
    }

    fun apply(point: Point) {
        val above = (point.y - pivot).coerceAtLeast(0f)
        val height = point.y + above * (tall - 1)
        point.set(point.x * wide * size + x, (height - CROWN) * size + CROWN + y, point.z + z)
    }

    companion object {
        val WORN = HatPose()
    }
}

private const val BRIM = 0.62f
private const val CROWN = 1f
private const val LOOSE = 3f
