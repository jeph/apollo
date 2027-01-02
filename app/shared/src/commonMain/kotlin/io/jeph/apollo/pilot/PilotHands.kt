package io.jeph.apollo.pilot

import io.jeph.apollo.control.PicturePoint

/** What Skydive's mouse and keyboard work with: a finger on a phone, a mouse on a computer. */
interface PilotHands {
    /** Where the pointer is in Skydive's picture. */
    val pointer: PicturePoint

    /** What Skydive saw before this may be somewhere else now. */
    val movedAt: Long

    /** The keys that are held, by Skydive's own names. They go into every report. */
    val held: Set<String>

    /** Whether a key or a button is down, including a grip saved for the next gesture. */
    val isHolding: Boolean

    /** Returns null once it is done. */
    suspend fun act(command: SkydiveCommand.OnScreen): Miss?

    /** At once, for the place that a confirmation shows. */
    fun move(x: Step, y: Step)

    /** Clicks where the pointer is, once the user has agreed. */
    suspend fun click(): Miss?

    /** Skydive waits this long before its next step. */
    fun rest(ms: Long)

    /** The user or the display moved things. */
    fun contentMoved()

    /** Lets go of everything at once, also in the middle of [act]. */
    fun letGo()
}
