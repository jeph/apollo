package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.Bedtime
import io.jeph.apollo.assistant.orb.Fade
import io.jeph.apollo.assistant.orb.SleepStage
import io.jeph.apollo.assistant.orb.smooth
import kotlin.math.sin
import kotlin.random.Random

/**
 * Plays a move now and then at rest. When it is time in its [bedtime], the moves are sleepy ones,
 * and at last it sleeps until something happens.
 */
internal class PipIdle(private val random: Random) {
    var bedtime = Bedtime()
    private var isAtRest = false
    private val fade = Fade { isAtRest }
    private val sleep = PipSleep()
    val hatChange = HatChange(random)
    val pop = PipPop()
    private val shares = FloatArray(IdlePart.entries.size)
    private val jolts = FloatArray(IdlePart.entries.size)
    private val allMoves =
        IdleMove.entries.flatMap { if (it.isRare) listOf(it) else listOf(it, it) }
    private val sleepyMoves = allMoves.filter { it.isSleepy }
    private val calmMoves = allMoves.filter { !it.isSleepy }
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
    val isAsleep get() = sleep.isAsleep
    val isGasping get() = sleep.isGasping
    val moving
        get() = isPlaying || fade.moving || sleep.moving || hatChange.isPlaying || pop.isPlaying

    val isPerforming
        get() = isPlaying || sleep.isStartled || hatChange.isPlaying || pop.isPlaying

    /** It shuts and opens its eyes itself. */
    val hasEyes get() = isPerforming || isAsleep

    /** From 0 while anything goes on to 1 at rest. */
    val rest get() = fade.shown

    /** How much of the z's is there. */
    val dreaming get() = fade.shown * if (sleep.depth > 0f) sleep.depth else 1f

    /** Of its nose or its dreams. */
    val hasBubbles
        get() = this[IdlePart.SNORE] > 0f ||
            maxOf(whole(IdlePart.DREAM_ONE), whole(IdlePart.DREAM_TWO)) > 0f

    /** The smile goes as its eyes shut. */
    var drowsy = 0f
        private set

    /** How much taller it is from the air in it, this many radians [ago]. */
    fun breath(ago: Float = 0f) = (BREATH + (DEEP_BREATH - BREATH) * sleep.depth) *
        fade.shown * sin(breathing - ago).toFloat()

    operator fun get(part: IdlePart) = whole(part) * fade.shown + jolts[part.ordinal]

    /** Without the fade, for what must not go backwards when something else begins. */
    fun whole(part: IdlePart) = shares[part.ordinal]

    /** [isDisturbed] by a touch or by being moved, which wakes it with a start. */
    fun advance(seconds: Float, ease: Float, isAtRest: Boolean, isDisturbed: Boolean) {
        this.isAtRest = isAtRest
        fade.advance(ease)
        if (fade.shown > 0f) {
            breathing += (BREATHS + (SLOW_BREATHS - BREATHS) * sleep.depth) * seconds
        }
        if (isDisturbed) quiet = 0f
        if (isDisturbed && isAsleep) {
            sleep.startle()
            habit.stop()
        }
        when {
            // Nobody saw it for a while, so it starts afresh.
            seconds > LONGEST_FRAME -> forget()

            isAtRest -> rest(seconds)

            fade.shown > 0f -> {
                quiet = 0f
                sleep.isAsleep = false
                habit.finish(seconds)
            }

            else -> stop()
        }
        sleep.advance(seconds)
        hatChange.advance(seconds)
        pop.advance(seconds)
        pose()
    }

    fun jump() {
        forget()
        pop.stop()
        isAtRest = false
        fade.jump()
        pose()
    }

    private fun rest(seconds: Float) {
        quiet += seconds
        val isBedtime = bedtime.stage(quiet) == SleepStage.ASLEEP
        val startsNothing = isBedtime || hatChange.isPlaying
        if (startsNothing) habit.finish(seconds) else habit.advance(seconds)
        sleep.isAsleep = isBedtime && !isPlaying && !hatChange.isPlaying
    }

    private fun stop() {
        quiet = 0f
        sleep.isAsleep = false
        habit.stop()
    }

    private fun forget() {
        stop()
        sleep.jump()
        hatChange.stop()
    }

    private fun pose() {
        shares.fill(0f)
        jolts.fill(0f)
        val playing = move.takeIf { isPlaying }
        playing?.tracks?.forEach { shares.add(it, habit.elapsed ?: 0f) }
        sleep.pose(shares, jolts)
        hatChange.pose(jolts)
        pop.pose(jolts)
        val isSleepy = sleep.depth > 0f || playing?.isSleepy == true
        val shut = maxOf(this[IdlePart.DOZE_INNER], this[IdlePart.DOZE_OUTER])
        drowsy = if (isSleepy) smooth(shut * SMILE_FADE) else 0f
    }

    private fun pick(): IdleMove {
        val isSleepy = bedtime.stage(quiet) == SleepStage.SLEEPY
        return (if (isSleepy) sleepyMoves else calmMoves).filter { it != move }.random(random)
    }
}

// In seconds.
private const val MIN_PAUSE = 8f
private const val MAX_PAUSE = 20f
private const val LONGEST_FRAME = 2f

private const val BREATH = 0.022f
private const val DEEP_BREATH = 0.042f

// In radians per second.
internal const val BREATHS = 1.8
private const val SLOW_BREATHS = 1.2

private const val SMILE_FADE = 1.6f
