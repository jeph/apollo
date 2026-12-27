package io.jeph.apollo.assistant.orb

import android.content.res.Resources
import android.graphics.Canvas
import io.jeph.apollo.overlay.FrameLoop

/** The assistant's bubble, in the [style] that the user chose. */
internal class AssistantOrb(
    private val resources: Resources,
    style: BubbleStyle,
    bedtime: Bedtime = Bedtime()
) {
    private var figure = style.figure(resources).apply { sleepAt(bedtime) }
    var bedtime = bedtime
        set(value) {
            field = value
            figure.sleepAt(value)
        }
    var style = style
        set(value) {
            if (field == value) return
            field = value
            val previous = figure
            figure = value.figure(resources).apply {
                mood = previous.mood
                edge = previous.edge
                live = previous.live
                sleepAt(bedtime)
                jumpToMood()
            }
        }

    var edge
        get() = figure.edge
        set(value) {
            if (figure.edge != value) figure.edge = value
        }
    var live
        get() = figure.live
        set(value) {
            figure.live = value
        }
    var mood
        get() = figure.mood
        set(value) {
            if (figure.mood != value) figure.mood = value
        }

    fun touch() = figure.touch()

    fun settleLive() = figure.settleLive()

    /** A silent bubble hardly moves, or not at all, so a sound has to [wake] it. */
    fun hear(user: Float, voice: Float, wake: () -> Unit) {
        figure.hear(user, voice)
        if (maxOf(user, voice) > 0f && figure.settled) wake()
    }

    /** [spot] is where the bubble is on the screen, or null while something else moves it. */
    fun draw(
        canvas: Canvas,
        place: OrbPlace,
        now: Long,
        frames: FrameLoop,
        still: Boolean,
        spot: OrbPlace?
    ) {
        val animate = frames.enabled
        if (animate) {
            figure.advance(now, spot, rolling = !still && !frames.saving)
        } else {
            figure.jumpToMood()
        }
        figure.draw(canvas, place)
        if (animate) figure.frameRate?.let(frames::pace)
    }
}
