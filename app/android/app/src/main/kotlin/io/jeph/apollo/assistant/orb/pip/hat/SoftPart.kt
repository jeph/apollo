package io.jeph.apollo.assistant.orb.pip.hat

/**
 * A part of a hat that swings, such as the tip of a nightcap. It runs along [joints], of which the
 * first [sewn] ones are fixed to the hat. Where all of them are, it is stiff and only has a shape.
 */
internal class SoftPart(
    val joints: List<Point>,
    val sewn: Int,
    /** How hard it is pulled back into its shape. */
    val stiffness: Float = 0f,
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
    init {
        require(joints.size == JOINTS)
    }

    fun mirrored() = SoftPart(
        joints.map { Point(-it.x, it.y, it.z) },
        sewn,
        stiffness,
        thickness,
        tip,
        flatX,
        flatZ,
        hangsBeside
    )
}

internal const val JOINTS = 7
