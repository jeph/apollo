package io.jeph.apollo.assistant.orb

import android.graphics.Canvas
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.overlay.BUBBLE_DIAMETER

/** One of the looks that the user can choose for the assistant's bubble. */
internal interface BubbleFigure {
    var mood: OrbMood

    /** Null in the open assistant, away from the edges. */
    var edge: OrbEdge?

    /** Null outside a Live call. */
    var live: BubbleLook?

    /** It hardly moves, or not at all, so a sound has to wake it. */
    val settled: Boolean

    /** Another hat would spoil what it does. */
    val isPerforming get() = false
    val isChangingHats get() = false

    /** Frames per second, or null once it stands still. */
    val frameRate: Int?

    /** How loud both sides of the call are, from 0 to 1. */
    fun hear(user: Float, voice: Float)

    /** Not every look sleeps. */
    fun sleepAt(bedtime: Bedtime) = Unit

    /** Not every look wears hats. */
    fun wear(hat: PipHat?) = Unit

    /**
     * Shows how it changed [from] another hat to the one that it wears by now. Returns whether it
     * does, because it doesn't while it sleeps or anything goes on.
     */
    fun showHatChange(from: PipHat?) = false

    /** The user touched it, even if that doesn't move it. */
    fun touch() = Unit

    /** Leaves nothing of a Live look behind for when the bubble is next drawn. */
    fun settleLive()

    /**
     * [spot] is where the bubble is on the screen, or null while something else moves it. It only
     * moves by itself at rest while it is [rolling].
     */
    fun advance(now: Long, spot: OrbPlace?, rolling: Boolean)

    /** Shows everything at once, without a transition. */
    fun jumpToMood()

    fun draw(canvas: Canvas, place: OrbPlace)
}

/** In dp from the centre of the bubble, with x pointing to the edge of the screen and y down. */
internal data class BadgePlace(val x: Float, val y: Float, val radius: Float)

/** Where a [badge] is on this bubble. [side] is 1 at the right edge of the screen, -1 at the left. */
internal fun OrbPlace.at(badge: BadgePlace, side: Float): OrbPlace {
    val dp = diameter / BUBBLE_DIAMETER
    return OrbPlace(
        centerX + badge.x * side * dp,
        centerY + badge.y * dp,
        2 * badge.radius * dp
    )
}
