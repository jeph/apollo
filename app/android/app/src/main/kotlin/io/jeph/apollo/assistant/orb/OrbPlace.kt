package io.jeph.apollo.assistant.orb

/** The share of its drawing that a bubble takes up. */
internal const val ORB_BODY_RATIO = 0.6f

/** The edge of the screen where the bubble waits. */
internal enum class OrbEdge { LEFT, RIGHT }

internal data class OrbPlace(val centerX: Float, val centerY: Float, val diameter: Float)
