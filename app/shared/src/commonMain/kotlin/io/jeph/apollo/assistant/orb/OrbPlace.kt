package io.jeph.apollo.assistant.orb

/** The share of its drawing that a bubble takes up. */
const val ORB_BODY_RATIO = 0.6f

/** The edge of the screen where the bubble waits. */
enum class OrbEdge { LEFT, RIGHT }

data class OrbPlace(val centerX: Float, val centerY: Float, val diameter: Float)
