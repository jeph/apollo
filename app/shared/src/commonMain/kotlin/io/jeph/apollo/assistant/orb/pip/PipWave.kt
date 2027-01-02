package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.Fade
import io.jeph.apollo.assistant.orb.smooth
import kotlin.math.abs
import kotlin.math.sin

/** The hand that Pip raises for news. It is down during a change of hats and on the way to one. */
internal class PipWave(
    hasNews: () -> Boolean,
    isChangingHats: () -> Boolean,
    private val canChangeHats: () -> Boolean
) {
    private val habit = Habit(length = { WAVE }, pause = { WAVE_PAUSE })

    /** In seconds. The hand goes up again by itself if no change of hats comes. */
    private var downFor = 0f
    private val givesWay get() = downFor > 0f && canChangeHats()
    private val fade = Fade { hasNews() && (isWaving || !(givesWay || isChangingHats())) }
    private val swing
        get() = habit.elapsed?.let {
            sin(it * WAVE_SPEED) * smooth(it / WAVE_FADE) * smooth((WAVE - it) / WAVE_FADE)
        } ?: 0f

    val isWaving get() = habit.elapsed != null
    val moving get() = fade.moving
    val isMakingWay get() = givesWay && raised > 0f

    /** From 0 to 1. */
    val raised get() = fade.shown
    val besideX get() = WAVE_WIDTH * swing
    val besideY get() = -WAVE_DIP * abs(swing)

    /** How far it is turned to the left, in radians. */
    val turn get() = -raised * (WAVE_TILT + WAVE_TURN * swing)

    /** Finishes a wave that has begun, and then takes the hand down. */
    fun makeWay() {
        downFor = LONGEST_WAY
    }

    fun hatChangeStarts() {
        downFor = 0f
    }

    fun advance(seconds: Float, ease: Float, rolling: Boolean) {
        downFor = (downFor - seconds).coerceAtLeast(0f)
        val wasDown = raised == 0f
        fade.advance(ease)
        when {
            raised == 0f -> habit.stop()
            !rolling || givesWay -> habit.finish(seconds)
            wasDown -> habit.start()
            else -> habit.advance(seconds)
        }
    }

    fun jump() {
        habit.stop()
        fade.jump()
    }
}

// In seconds.
private const val WAVE = 1.35f
private const val WAVE_PAUSE = 2.65f
private const val WAVE_FADE = 0.18f

/** Enough for a whole wave and the way down. */
private const val LONGEST_WAY = 3f

private const val WAVE_SPEED = 9.4f
private const val WAVE_WIDTH = 0.06f
private const val WAVE_DIP = 0.02f
private const val WAVE_TILT = 0.12f
private const val WAVE_TURN = 0.38f
