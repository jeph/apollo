package io.jeph.apollo.assistant.orb.pip.hat

/** How a hat sits on Pip's head. Distances are in radii of the head. */
internal class HatFit(
    /** How far it is pulled over the face and to the left, in radians. */
    val forward: Float = 0f,
    val aside: Float = 0f,
    /** What its stiff parts fill, which the shader skips everything outside of. */
    val box: HatBox,
    /** Its brim or its top leans while the head moves. */
    val isLimp: Boolean = false,
    val parts: List<SoftPart> = emptyList(),
    /** The radius of a glass ball around the head. */
    val glass: Float = 0f,
    /** If only the head holds its pieces together, it falls apart in the air. */
    val isOnePiece: Boolean = true,
    val shines: Boolean = false,
    val spins: Boolean = false
) {
    private val atRest by lazy {
        HatShape(parts).apply { update(box, parts.map(SoftPart::joints), slack = 0f) }
    }

    /** How far it reaches from the middle of the head to either side and up. */
    val side get() = maxOf(-atRest.low.first(), atRest.high.first())
    val top get() = atRest.high[1]
}

/** Turns with the head, and by how the hat of this [fit] sits on it or [roll]s off it. */
internal fun Turn.point(fit: HatFit, yaw: Float, pitch: Float, roll: Float = 0f) {
    reset()
    aroundZ(roll)
    aroundY(yaw)
    aroundX(pitch + fit.forward)
    aroundZ(fit.aside)
}

internal class HatBox(
    x: ClosedFloatingPointRange<Float>,
    y: ClosedFloatingPointRange<Float>,
    z: ClosedFloatingPointRange<Float>
) {
    val axes = listOf(x, y, z)
}
