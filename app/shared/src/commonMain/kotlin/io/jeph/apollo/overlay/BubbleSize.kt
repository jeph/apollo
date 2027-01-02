package io.jeph.apollo.overlay

// In dp.
const val BUBBLE_DIAMETER = 64
const val BUBBLE_RADIUS = BUBBLE_DIAMETER / 2
const val DOCK_INSET = BUBBLE_RADIUS + 10
const val EDGE_OVERHANG = 5

/** From the centre of a docked bubble to the side of its window that faces the screen. */
const val DOCK_REACH = BUBBLE_RADIUS + EDGE_OVERHANG
