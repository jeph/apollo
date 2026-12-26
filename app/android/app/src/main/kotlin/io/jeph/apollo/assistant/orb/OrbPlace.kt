package io.jeph.apollo.assistant.orb

internal const val ORB_BODY_RATIO = 0.6f

/** A bubble's diameter where the canvas around it reaches from -1 to 1. */
internal const val BODY_REACH = 2 * ORB_BODY_RATIO

/** The edge of the screen where the bubble waits. */
internal enum class OrbEdge { LEFT, RIGHT }

internal data class OrbPlace(val centerX: Float, val centerY: Float, val diameter: Float)
