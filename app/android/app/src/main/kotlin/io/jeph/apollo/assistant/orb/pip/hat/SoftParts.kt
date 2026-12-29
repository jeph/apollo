package io.jeph.apollo.assistant.orb.pip.hat

import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

internal val EAR_FLAP = SoftPart(
    joints = listOf(
        Point(x = 0.93f, y = 0.5f, z = 0.08f),
        Point(x = 1.03f, y = 0.32f, z = 0.08f),
        Point(x = 1.11f, y = 0.14f, z = 0.08f),
        Point(x = 1.15f, y = -0.04f, z = 0.08f),
        Point(x = 1.17f, y = -0.2f, z = 0.08f),
        Point(x = 1.17f, y = -0.34f, z = 0.08f),
        Point(x = 1.16f, y = -0.46f, z = 0.08f)
    ),
    sewn = 2,
    thickness = { 0.15f + 0.1f * smoothstep(0f, 0.5f, it) - 0.03f * smoothstep(0.8f, 1f, it) },
    flatX = 1.35f,
    flatZ = 0.75f
)

internal val FEZ_TASSEL = SoftPart(
    joints = listOf(
        Point(x = 0f, y = 1.45f, z = 0f),
        Point(x = 0.27f, y = 1.46f, z = 0.16f),
        Point(x = 0.5f, y = 1.4f, z = 0.28f),
        Point(x = 0.6f, y = 1.24f, z = 0.34f),
        Point(x = 0.62f, y = 1.08f, z = 0.36f),
        Point(x = 0.63f, y = 0.93f, z = 0.37f),
        Point(x = 0.64f, y = 0.78f, z = 0.38f)
    ),
    sewn = 3,
    give = 1.6f,
    thickness = {
        0.028f + 0.06f * smoothstep(0.62f, 0.7f, it) + 0.035f * smoothstep(0.7f, 1f, it)
    },
    hangsBeside = { height -> 0.84f - 0.22f * (height - 0.6f).coerceAtLeast(0f) / 0.82f }
)

internal val GRADUATION_TASSEL = SoftPart(
    joints = listOf(
        Point(x = 0f, y = 1.2f, z = 0f),
        Point(x = 0.42f, y = 1.21f, z = 0.22f),
        Point(x = 0.82f, y = 1.18f, z = 0.42f),
        Point(x = 0.88f, y = 1f, z = 0.46f),
        Point(x = 0.89f, y = 0.83f, z = 0.47f),
        Point(x = 0.9f, y = 0.66f, z = 0.48f),
        Point(x = 0.9f, y = 0.5f, z = 0.48f)
    ),
    sewn = 3,
    give = 1.6f,
    thickness = {
        0.026f + 0.055f * smoothstep(0.66f, 0.72f, it) + 0.03f * smoothstep(0.72f, 1f, it)
    },
    hangsBeside = { height ->
        if (height > 0.45f) sqrt((1.34f - height * height).coerceAtLeast(0f)) else 1.06f
    }
)

internal val ANTENNA = SoftPart(
    joints = listOf(
        Point(x = 0.62f, y = 1.06f, z = 0f),
        Point(x = 0.68f, y = 1.16f, z = 0f),
        Point(x = 0.74f, y = 1.27f, z = 0f),
        Point(x = 0.8f, y = 1.38f, z = 0f),
        Point(x = 0.86f, y = 1.49f, z = 0f),
        Point(x = 0.92f, y = 1.6f, z = 0f),
        Point(x = 0.98f, y = 1.7f, z = 0f)
    ),
    sewn = 2,
    give = 0.6f,
    thickness = { 0.03f },
    tip = 0.1f
)

internal val WIZARD_CONE = SoftPart(
    joints = listOf(
        Point(x = 0f, y = 0.66f, z = 0f),
        Point(x = 0f, y = 0.95f, z = 0f),
        Point(x = -0.01f, y = 1.24f, z = 0f),
        Point(x = 0.02f, y = 1.51f, z = 0f),
        Point(x = 0.12f, y = 1.74f, z = 0f),
        Point(x = 0.3f, y = 1.89f, z = 0f),
        Point(x = 0.52f, y = 1.9f, z = 0f)
    ),
    sewn = 2,
    give = 0.7f,
    thickness = { taper(0.7f, 0.035f, 0.8f, it) }
)

internal val HORN = SoftPart(
    joints = listOf(
        Point(x = 0.86f, y = 0.72f, z = 0f),
        Point(x = 1.08f, y = 0.74f, z = 0f),
        Point(x = 1.28f, y = 0.83f, z = 0f),
        Point(x = 1.42f, y = 1f, z = 0f),
        Point(x = 1.48f, y = 1.2f, z = 0f),
        Point(x = 1.45f, y = 1.4f, z = 0f),
        Point(x = 1.36f, y = 1.58f, z = 0f)
    ),
    sewn = JOINTS,
    thickness = { taper(0.21f, 0.025f, 1.15f, it) }
)

internal val JESTER_HORN = SoftPart(
    joints = listOf(
        Point(x = 0.4f, y = 0.78f, z = 0.1f),
        Point(x = 0.72f, y = 1.05f, z = 0.1f),
        Point(x = 0.98f, y = 1.22f, z = 0.12f),
        Point(x = 1.22f, y = 1.2f, z = 0.14f),
        Point(x = 1.38f, y = 1.02f, z = 0.16f),
        Point(x = 1.45f, y = 0.8f, z = 0.18f),
        Point(x = 1.46f, y = 0.6f, z = 0.2f)
    ),
    sewn = 2,
    thickness = { taper(0.42f, 0.075f, 0.62f, it) },
    tip = 0.13f
)

internal val JESTER_CREST = SoftPart(
    joints = listOf(
        Point(x = 0f, y = 0.8f, z = -0.1f),
        Point(x = 0f, y = 1.15f, z = -0.1f),
        Point(x = 0.02f, y = 1.45f, z = -0.06f),
        Point(x = 0.1f, y = 1.68f, z = 0.02f),
        Point(x = 0.26f, y = 1.78f, z = 0.12f),
        Point(x = 0.42f, y = 1.7f, z = 0.22f),
        Point(x = 0.5f, y = 1.52f, z = 0.3f)
    ),
    sewn = 2,
    thickness = { taper(0.42f, 0.075f, 0.62f, it) },
    tip = 0.13f
)

internal val SANTA_CONE = SoftPart(
    joints = listOf(
        Point(x = 0f, y = 0.62f, z = 0f),
        Point(x = 0.02f, y = 0.95f, z = 0f),
        Point(x = 0.14f, y = 1.26f, z = 0.02f),
        Point(x = 0.44f, y = 1.42f, z = 0.06f),
        Point(x = 0.78f, y = 1.32f, z = 0.1f),
        Point(x = 1.05f, y = 1.06f, z = 0.14f),
        Point(x = 1.2f, y = 0.72f, z = 0.18f)
    ),
    sewn = 2,
    thickness = { taper(0.86f, 0.1f, 0.72f, it) },
    tip = 0.24f
)

internal val NIGHTCAP_CONE = SoftPart(
    joints = listOf(
        Point(x = 0f, y = 0.62f, z = 0f),
        Point(x = -0.04f, y = 0.95f, z = 0f),
        Point(x = -0.24f, y = 1.24f, z = 0.04f),
        Point(x = -0.6f, y = 1.32f, z = 0.1f),
        Point(x = -0.98f, y = 1.1f, z = 0.16f),
        Point(x = -1.2f, y = 0.72f, z = 0.22f),
        Point(x = -1.27f, y = 0.3f, z = 0.26f)
    ),
    sewn = 2,
    thickness = { taper(0.86f, 0.09f, 0.62f, it) },
    tip = 0.21f
)

internal val EAR_UP = SoftPart(
    joints = listOf(
        Point(x = -0.33f, y = 0.95f, z = 0f),
        Point(x = -0.36f, y = 1.15f, z = 0f),
        Point(x = -0.4f, y = 1.35f, z = 0f),
        Point(x = -0.44f, y = 1.55f, z = 0f),
        Point(x = -0.48f, y = 1.74f, z = 0f),
        Point(x = -0.51f, y = 1.92f, z = 0f),
        Point(x = -0.53f, y = 2.06f, z = 0f)
    ),
    sewn = 2,
    give = 0.8f,
    thickness = { 0.11f + 0.115f * sin(EAR * it.pow(0.8f)) - 0.03f * it },
    flatZ = 1.7f
)

internal val EAR_BENT = SoftPart(
    joints = listOf(
        Point(x = 0.33f, y = 0.95f, z = 0f),
        Point(x = 0.37f, y = 1.16f, z = 0f),
        Point(x = 0.43f, y = 1.36f, z = 0.01f),
        Point(x = 0.53f, y = 1.55f, z = 0.03f),
        Point(x = 0.7f, y = 1.65f, z = 0.07f),
        Point(x = 0.88f, y = 1.57f, z = 0.12f),
        Point(x = 0.98f, y = 1.38f, z = 0.16f)
    ),
    sewn = 2,
    give = 0.8f,
    thickness = { 0.11f + 0.115f * sin(EAR * it.pow(0.8f)) - 0.03f * it },
    flatZ = 1.7f
)

internal val PLUME = SoftPart(
    joints = listOf(
        Point(x = 0f, y = 1.12f, z = 0f),
        Point(x = 0f, y = 1.4f, z = -0.05f),
        Point(x = 0f, y = 1.62f, z = -0.2f),
        Point(x = 0f, y = 1.7f, z = -0.45f),
        Point(x = 0f, y = 1.6f, z = -0.72f),
        Point(x = 0f, y = 1.38f, z = -0.95f),
        Point(x = 0f, y = 1.1f, z = -1.12f)
    ),
    sewn = 2,
    give = 0.8f,
    thickness = { 0.08f + 0.12f * sin(PLUME_CURVE * it.pow(0.7f)) }
)

internal val DEVIL_HORN = SoftPart(
    joints = listOf(
        Point(x = 0.5f, y = 0.86f, z = 0f),
        Point(x = 0.6f, y = 1f, z = 0f),
        Point(x = 0.72f, y = 1.12f, z = 0f),
        Point(x = 0.84f, y = 1.24f, z = 0f),
        Point(x = 0.92f, y = 1.38f, z = 0f),
        Point(x = 0.92f, y = 1.54f, z = 0f),
        Point(x = 0.84f, y = 1.7f, z = 0f)
    ),
    sewn = JOINTS,
    thickness = { taper(0.19f, 0.02f, 1.1f, it) }
)

internal val FEELER = SoftPart(
    joints = listOf(
        Point(x = 0.42f, y = 0.96f, z = 0f),
        Point(x = 0.48f, y = 1.12f, z = 0f),
        Point(x = 0.55f, y = 1.28f, z = 0f),
        Point(x = 0.63f, y = 1.43f, z = 0f),
        Point(x = 0.72f, y = 1.57f, z = 0f),
        Point(x = 0.8f, y = 1.7f, z = 0f),
        Point(x = 0.86f, y = 1.82f, z = 0f)
    ),
    sewn = 2,
    give = 0.7f,
    thickness = { 0.045f },
    tip = 0.19f
)

internal val STALK = SoftPart(
    joints = listOf(
        Point(x = 0f, y = 0.98f, z = 0f),
        Point(x = 0f, y = 1.08f, z = 0f),
        Point(x = 0.01f, y = 1.18f, z = 0f),
        Point(x = 0.02f, y = 1.27f, z = 0f),
        Point(x = 0.04f, y = 1.36f, z = 0f),
        Point(x = 0.05f, y = 1.44f, z = 0f),
        Point(x = 0.05f, y = 1.52f, z = 0f)
    ),
    sewn = 2,
    give = 0.6f,
    thickness = { 0.05f },
    tip = 0.76f
)

internal val HEART_SPRING = SoftPart(
    joints = listOf(
        Point(x = 0.4f, y = 0.96f, z = 0f),
        Point(x = 0.45f, y = 1.08f, z = 0f),
        Point(x = 0.5f, y = 1.2f, z = 0f),
        Point(x = 0.55f, y = 1.31f, z = 0f),
        Point(x = 0.6f, y = 1.42f, z = 0f),
        Point(x = 0.65f, y = 1.52f, z = 0f),
        Point(x = 0.7f, y = 1.62f, z = 0f)
    ),
    sewn = 2,
    give = 0.7f,
    thickness = { 0.045f },
    tip = 0.34f
)

internal val WITCH_CONE = SoftPart(
    joints = listOf(
        Point(x = 0f, y = 0.66f, z = 0f),
        Point(x = 0f, y = 0.96f, z = 0f),
        Point(x = 0.03f, y = 1.26f, z = 0f),
        Point(x = -0.02f, y = 1.54f, z = 0f),
        Point(x = -0.18f, y = 1.76f, z = 0f),
        Point(x = -0.42f, y = 1.85f, z = 0f),
        Point(x = -0.66f, y = 1.74f, z = 0f)
    ),
    sewn = 2,
    give = 0.7f,
    thickness = { taper(0.72f, 0.04f, 0.75f, it) }
)

private fun taper(start: Float, end: Float, power: Float, along: Float) =
    start + (end - start) * along.pow(power)

private fun smoothstep(from: Float, to: Float, x: Float): Float {
    val share = ((x - from) / (to - from)).coerceIn(0f, 1f)
    return share * share * (1 + 2 * (1 - share))
}

/** An ear is widest a little below its middle, and nearly pointed at its end. */
private const val EAR = 0.93f * 3.1416f

/** A plume is widest before its middle and pointed at its end. */
private const val PLUME_CURVE = 3f
