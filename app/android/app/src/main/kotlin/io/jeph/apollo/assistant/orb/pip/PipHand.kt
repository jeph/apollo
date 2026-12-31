package io.jeph.apollo.assistant.orb.pip

import kotlin.math.cos
import kotlin.math.sin

/** In radii of the bubble from its centre, with y pointing up. */
internal data class Spot(val x: Float, val y: Float)

/** The same place on the body when it is [turned] to the side and when it looks [ahead]. */
internal data class HandPlace(val turned: Spot, val ahead: Spot)

/** Where the hands go. The inner one is on the side of the middle of the screen. */
internal enum class PipPose(val inner: HandPlace, val outer: HandPlace) {
    REST(
        inner = HandPlace(
            turned = Spot(x = -0.84f, y = -0.42f),
            ahead = Spot(x = -0.74f, y = -0.5f)
        ),
        outer = HandPlace(
            turned = Spot(x = 0.62f, y = -0.6f),
            ahead = Spot(x = 0.74f, y = -0.5f)
        )
    ),
    THINK(
        inner = HandPlace(
            turned = Spot(x = -0.5f, y = -0.76f),
            ahead = Spot(x = -0.22f, y = -0.78f)
        ),
        outer = HandPlace(
            turned = Spot(x = -0.02f, y = -0.57f),
            ahead = Spot(x = 0.24f, y = -0.59f)
        )
    ),
    WAVE(
        inner = HandPlace(
            turned = Spot(x = -0.86f, y = 0.56f),
            ahead = Spot(x = -0.84f, y = 0.52f)
        ),
        outer = REST.outer
    ),
    CAST(
        inner = HandPlace(
            turned = Spot(x = -0.97f, y = -0.22f),
            ahead = Spot(x = -0.92f, y = -0.26f)
        ),
        outer = REST.outer
    ),
    LISTEN(
        inner = HandPlace(
            turned = Spot(x = -0.9f, y = 0.12f),
            ahead = Spot(x = -0.86f, y = 0.1f)
        ),
        outer = REST.outer
    ),
    TALK(
        inner = HandPlace(
            turned = Spot(x = -0.92f, y = -0.25f),
            ahead = Spot(x = -0.86f, y = -0.3f)
        ),
        outer = HandPlace(
            turned = Spot(x = 0.8f, y = -0.34f),
            ahead = Spot(x = 0.86f, y = -0.3f)
        )
    ),
    COVER_EARS(
        inner = HandPlace(
            turned = Spot(x = -0.8f, y = 0.1f),
            ahead = Spot(x = -0.76f, y = 0.09f)
        ),
        outer = HandPlace(
            turned = Spot(x = 0.66f, y = 0.08f),
            ahead = Spot(x = 0.76f, y = 0.09f)
        )
    ),
    STRETCH(
        inner = HandPlace(
            turned = Spot(x = -0.82f, y = 0.74f),
            ahead = Spot(x = -0.82f, y = 0.74f)
        ),
        outer = HandPlace(
            turned = Spot(x = 0.64f, y = 0.76f),
            ahead = Spot(x = 0.82f, y = 0.74f)
        )
    ),
    RUB_EYE(
        inner = HandPlace(
            turned = Spot(x = -0.5f, y = 0.02f),
            ahead = Spot(x = -0.27f, y = 0.02f)
        ),
        outer = REST.outer
    )
}

internal class PipHand(private val rest: HandPlace) {
    private var turned = 1f
    var x = rest.turned.x
        private set
    var y = rest.turned.y
        private set

    /** The body is between it and the user. */
    var isBehind = false
        private set

    /** Starts from its place at rest on a body that is this far [turned] to the side. */
    fun rest(turned: Float) {
        this.turned = turned
        reach(rest, 1f)
    }

    /** Goes this [share] of the way to a place beside the [place]. */
    fun reach(place: HandPlace, share: Float, besideX: Float = 0f, besideY: Float = 0f) {
        val (side, ahead) = place
        x += (ahead.x + (side.x - ahead.x) * turned + besideX - x) * share
        y += (ahead.y + (side.y - ahead.y) * turned + besideY - y) * share
    }

    fun shift(byX: Float, byY: Float) {
        x += byX
        y += byY
    }

    /** Stays at a body that leans to the left and is squashed towards its lowest point. */
    fun follow(lean: Float, squash: Float) {
        val leftward = x * cos(lean) - y * sin(lean)
        val upward = x * sin(lean) + y * cos(lean)
        x = leftward * (1 + PIP_WIDENING * squash)
        y = (upward + PIP_SIZE) * (1 - squash) - PIP_SIZE
    }

    /** Goes around the body with it by this [angle] to the left, in radians. */
    fun orbit(angle: Float) {
        isBehind = x * sin(angle) + HAND_DEPTH * cos(angle) < 0
        x = x * cos(angle) - HAND_DEPTH * sin(angle)
    }
}

/** How far the hands are in front of the middle of the body. */
private const val HAND_DEPTH = 0.28f

/** The radius of the body. */
internal const val PIP_SIZE = 0.82f

/** How much wider the body gets for how much lower it gets. */
internal const val PIP_WIDENING = 0.6f
