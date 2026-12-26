package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.Fade
import io.jeph.apollo.assistant.orb.smooth
import kotlin.math.sin
import kotlin.random.Random

/** Plays a move now and then at rest. After a few quiet minutes, every other one is a sleepy one. */
internal class PipIdle(private val random: Random) {
    private var isAtRest = false
    private val fade = Fade { isAtRest }
    private val shares = FloatArray(IdlePart.entries.size)
    private val calmMoves = MovePool(IdleMove.entries.filter { !it.isSleepy })
    private val sleepyMoves = MovePool(IdleMove.entries.filter { it.isSleepy })
    private var quiet = 0f
    private var breathing = 0.0
    private val habit = Habit(
        length = {
            val next = pick()
            move = next
            next.seconds
        },
        pause = { MIN_PAUSE + (MAX_PAUSE - MIN_PAUSE) * random.nextFloat() }
    )

    /** The current move, or the last one. */
    var move: IdleMove? = null
        private set
    val isPlaying get() = habit.elapsed != null
    val moving get() = isPlaying || fade.moving

    /** From 0 while anything goes on to 1 at rest. */
    val rest get() = fade.shown

    /** The smile goes as its eyes shut. */
    var drowsy = 0f
        private set

    /** How much taller it is from the air in it, this many radians [ago]. */
    fun breath(ago: Float = 0f) = BREATH * fade.shown * sin(breathing - ago).toFloat()

    operator fun get(part: IdlePart) = whole(part) * fade.shown

    /** Without the fade, for what must not go backwards when something else begins. */
    fun whole(part: IdlePart) = shares[part.ordinal]

    fun advance(seconds: Float, ease: Float, isAtRest: Boolean) {
        this.isAtRest = isAtRest
        fade.advance(ease)
        if (fade.shown > 0f) breathing += BREATHS * seconds
        when {
            // Nobody saw it for a while, so it starts afresh.
            seconds > LONGEST_FRAME -> stop()

            isAtRest -> {
                quiet += seconds
                habit.advance(seconds)
            }

            fade.shown > 0f -> {
                quiet = 0f
                habit.finish(seconds)
            }

            else -> stop()
        }
        pose()
    }

    fun jump() {
        stop()
        isAtRest = false
        fade.jump()
        pose()
    }

    private fun stop() {
        quiet = 0f
        habit.stop()
    }

    private fun pose() {
        shares.fill(0f)
        drowsy = 0f
        val seconds = habit.elapsed ?: return
        val move = move ?: return
        for (track in move.tracks) {
            val share = track.curve.at(seconds)
            for (part in track.parts) shares[part.ordinal] += share
        }
        if (move.isSleepy) {
            val shut = maxOf(this[IdlePart.DOZE_INNER], this[IdlePart.DOZE_OUTER])
            drowsy = smooth(shut * SMILE_FADE)
        }
    }

    private fun pick(): IdleMove {
        val isSleepy = quiet >= SLEEPY_AFTER && move?.isSleepy != true
        return (if (isSleepy) sleepyMoves else calmMoves).next(random)
    }
}

/** Draws one of its moves, and never the same twice in a row. */
private class MovePool(moves: List<IdleMove>) {
    private val chances = moves.flatMap { if (it.isRare) listOf(it) else listOf(it, it) }
    private var last: IdleMove? = null

    fun next(random: Random): IdleMove {
        var next = chances.random(random)
        while (next == last) next = chances.random(random)
        last = next
        return next
    }
}

// In seconds.
private const val MIN_PAUSE = 8f
private const val MAX_PAUSE = 20f
private const val SLEEPY_AFTER = 180f
private const val LONGEST_FRAME = 2f

private const val BREATH = 0.022f

/** In radians per second. */
internal const val BREATHS = 1.8

private const val SMILE_FADE = 1.6f
