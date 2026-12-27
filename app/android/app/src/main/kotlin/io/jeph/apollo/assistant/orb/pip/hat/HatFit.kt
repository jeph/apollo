package io.jeph.apollo.assistant.orb.pip.hat

/** How a hat sits on Pip's head and moves with it. Distances are in radii of the head. */
internal class HatFit(
    /** How far it is pulled over the face and to the left, in radians. */
    val forward: Float = 0f,
    val aside: Float = 0f,
    /** How much it slips and jumps on the head, from 0 for a tight fit. */
    val loose: Float,
    /** How stiff its soft top and its brim are. */
    val spring: Float = 200f,
    /** What its stiff parts fill, which the shader skips everything outside of. */
    val box: HatBox,
    val parts: List<SoftPart> = emptyList(),
    /** The radius of a glass ball around the head. */
    val glass: Float = 0f,
    val shines: Boolean = false,
    val spins: Boolean = false
) {
    private val atRest by lazy {
        RopeShape(parts).apply { update(box, parts.map(SoftPart::joints), slack = 0f) }
    }

    /** How far it reaches from the middle of the head to either side and up. */
    val side get() = maxOf(-atRest.low.first(), atRest.high.first())
    val top get() = atRest.high[1]
}

internal class HatBox(
    x: ClosedFloatingPointRange<Float>,
    y: ClosedFloatingPointRange<Float>,
    z: ClosedFloatingPointRange<Float>
) {
    val axes = listOf(x, y, z)
}
