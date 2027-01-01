package io.jeph.apollo.assistant.orb.pictures.scenes

import io.jeph.apollo.assistant.orb.Bedtime
import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.OrbEdge
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.pip.HatMove
import io.jeph.apollo.assistant.orb.pip.IdleMove
import io.jeph.apollo.assistant.orb.pip.PopMove
import io.jeph.apollo.assistant.orb.pip.hat.PipHat

/** Pip moves across the screen for this long, in his own diameters per second with y down. */
internal data class Drag(val speedX: Float, val speedY: Float, val millis: Int)

/** He puts on the hat of the scene and takes off the [old] one. */
internal data class NewHat(val move: HatMove, val old: PipHat?)

/** What Apollo tells Pip, without which he just rests. */
internal data class PipLook(
    val edge: OrbEdge? = OrbEdge.RIGHT,
    val mood: OrbMood = OrbMood.RESTING,
    val live: BubbleLook? = null,
    val userLevel: Float = 0f,
    val voiceLevel: Float = 0f
) {
    fun inputs(): Map<String, Any> = buildMap {
        put("edge", edge.label)
        put("mood", mood.label)
        live?.let {
            put("live", it.look.label)
            put("hermes_working", it.isHermesWorking)
            put("muted", it.isMuted)
            put("on_hold", it.isOnHold)
            put("user_level", userLevel)
            put("voice_level", voiceLevel)
        }
    }
}

/**
 * Something that Pip does, and when to draw him. It begins at 0 ms, after he has had the look
 * [before] for a second. Everything that can differ between two scenes is in here.
 */
internal data class PipScene(
    val name: String,
    /** In milliseconds since the scene began, each with the end of its picture's name. */
    val times: Map<String, Int>,
    val look: PipLook = PipLook(),
    val before: PipLook = PipLook(look.edge),
    val hat: PipHat? = null,
    val idleMove: IdleMove? = null,
    val newHat: NewHat? = null,
    val pop: PopMove? = null,
    val drag: Drag? = null,
    /** When Skydive does something. */
    val casts: List<Int> = emptyList(),
    /** How much of the levels of its look is heard, for [LOUDNESS_MILLIS] each, over and over. */
    val loudness: List<Float> = listOf(1f),
    /** He falls asleep as the scene begins. */
    val isAsleep: Boolean = false,
    val touchedAt: Int? = null,
    /** Between 0 and 1, for what Pip does after a while of a random length. */
    val chance: Float = EVEN_CHANCE,
    /** Without animations he shows everything at once and stands still. */
    val isAnimated: Boolean = true
) {
    val bedtime
        get() = when {
            isAsleep -> Bedtime(awake = 1, sleepy = 0)
            idleMove?.isSleepy == true -> Bedtime(awake = 0, sleepy = null)
            else -> Bedtime(awake = null)
        }

    fun pictureName(time: String) = "$name-$time"

    /** What isn't in here is as in a [PipScene] with nothing but a name and times. */
    fun inputs(): Map<String, Any> = look.inputs() + buildMap {
        put("before", before.inputs())
        hat?.let { put("hat", it.label) }
        idleMove?.let { put("idle_move", it.label) }
        newHat?.let {
            put("hat_move", it.move.label)
            put("old_hat", it.old.label)
        }
        pop?.let { put("pop", it.label) }
        drag?.let {
            put("drag_speed_x", it.speedX)
            put("drag_speed_y", it.speedY)
            put("drag_ms", it.millis)
        }
        if (casts.isNotEmpty()) put("casts_ms", casts)
        if (loudness.size > 1) put("loudness_every_${LOUDNESS_MILLIS}_ms", loudness)
        if (isAsleep) put("asleep", true)
        touchedAt?.let { put("touched_ms", it) }
        put("chance", chance)
        put("animated", isAnimated)
    }
}

/** As in the names of pictures. */
internal val Enum<*>?.label get() = this?.name?.lowercase()?.replace('_', '-') ?: "none"

internal const val LOUDNESS_MILLIS = 100
private const val EVEN_CHANCE = 0.5f
