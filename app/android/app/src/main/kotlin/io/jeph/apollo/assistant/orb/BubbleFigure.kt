package io.jeph.apollo.assistant.orb

import android.graphics.Canvas

/** One of the looks that the user can choose for the assistant's bubble. */
internal interface BubbleFigure {
    var mood: OrbMood

    /** Whether the bubble is at the right edge of the screen. */
    var mirrored: Boolean

    /** Null outside a Live call. */
    var live: BubbleLook?

    /** It hardly moves, or not at all, so a sound has to wake it. */
    val settled: Boolean

    /** Frames per second, or null once it stands still. */
    val frameRate: Int?
    val sharingBadge: BadgePlace

    /** How loud both sides of the call are, from 0 to 1. */
    fun hear(user: Float, voice: Float)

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
