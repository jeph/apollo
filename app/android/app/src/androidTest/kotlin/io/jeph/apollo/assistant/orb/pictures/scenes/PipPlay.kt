package io.jeph.apollo.assistant.orb.pictures.scenes

import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.IdleMove
import io.jeph.apollo.assistant.orb.pip.PipMotion
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import kotlin.random.Random

/** Plays a [scene] with a clock of its own, so that it is the same every time. */
internal class PipPlay(private val scene: PipScene) {
    val pip = PipMotion(
        SteadyRandom(scene.chance, pick = scene.idleMove?.let(PICKS::getValue) ?: 0),
        scene.hat?.fit
    )
    private var now = 0L
    private var spot = OrbPlace(centerX = 0f, centerY = 0f, diameter = 1f)

    /**
     * Calls [draw] for every frame of the scene with the times whose picture it is, mostly none.
     * Pip has to be drawn then too, because he keeps the picture of a hat until it has changed.
     * Whoever draws him has to know of both hats, so [changeHats] tells him of the old one and
     * returns what [PipMotion.changeHats] does.
     */
    fun perform(changeHats: (old: PipHat?) -> Boolean, draw: (times: Set<String>) -> Unit) {
        pip.idle.bedtime = scene.bedtime
        show(scene.before)
        pip.jumpToMood()
        if (!scene.isAnimated) return standStill(draw)
        repeat(SETTLING_MILLIS / STEP_MILLIS) { step() }
        scene.idleMove?.let(::waitFor)
        if (scene.isAsleep) pip.stepUntil({ idle.isAsleep }, ::step)
        begin(changeHats)
        for (millis in 0..scene.times.values.max() step STEP_MILLIS) {
            hear(millis)
            if (millis > 0) {
                scene.drag?.let { if (millis <= it.millis) follow(it) }
                step()
            }
            draw(scene.times.filterValues { it == millis }.keys)
            if (millis in scene.casts) pip.wand.cast()
            if (millis == scene.touchedAt) pip.isTouched = true
        }
    }

    private fun standStill(draw: (times: Set<String>) -> Unit) {
        show(scene.look)
        pip.jumpToMood()
        draw(scene.times.keys)
    }

    private fun begin(changeHats: (old: PipHat?) -> Boolean) {
        show(scene.look)
        scene.pop?.let(pip.idle.pop::start)
        scene.newHat?.let {
            check(changeHats(it.old)) { "Pip doesn't change hats in ${scene.name}" }
            pip.idle.hatChange.start(it.move)
        }
    }

    private fun show(look: PipLook) {
        pip.edge = look.edge
        pip.mood = look.mood
        pip.live = look.live
        pip.userLevel = look.userLevel
        pip.voiceLevel = look.voiceLevel
    }

    private fun hear(millis: Int) {
        val share = scene.loudness[millis / LOUDNESS_MILLIS % scene.loudness.size]
        pip.userLevel = scene.look.userLevel * share
        pip.voiceLevel = scene.look.voiceLevel * share
    }

    private fun waitFor(move: IdleMove) {
        pip.stepUntil({ idle.isPlaying }, ::step)
        check(pip.idle.move == move) { "Pip does ${pip.idle.move} in ${scene.name}" }
    }

    private fun follow(drag: Drag) {
        val seconds = STEP_MILLIS / MILLIS_PER_SECOND
        spot = spot.copy(
            centerX = spot.centerX + drag.speedX * seconds,
            centerY = spot.centerY + drag.speedY * seconds
        )
    }

    private fun step() {
        now += STEP_MILLIS
        pip.advance(now, spot, rolling = true)
    }
}

/** Takes the same [share] of everything, and always the one at [pick] out of several. */
private class SteadyRandom(private val share: Float, private val pick: Int) : Random() {
    override fun nextBits(bitCount: Int) = error("Pip needs a random number of a new kind")

    override fun nextFloat() = share

    override fun nextInt(until: Int) = pick.coerceAtMost(until - 1)
}

/** What to pick for every move, as only Pip himself knows what he picks from. */
private val PICKS by lazy { IdleMove.entries.associateWith(::pickFor) }

private fun pickFor(move: IdleMove): Int {
    val scene = PipScene("look for a move", times = emptyMap(), idleMove = move)
    return (0..2 * IdleMove.entries.size).first { pick ->
        var now = 0L
        val pip = PipMotion(SteadyRandom(scene.chance, pick)).apply {
            idle.bedtime = scene.bedtime
            jumpToMood()
        }
        pip.stepUntil({ idle.isPlaying }) {
            now += STEP_MILLIS
            pip.advance(now, spot = null, rolling = true)
        }
        pip.idle.move == move
    }
}

private fun PipMotion.stepUntil(hasBegun: PipMotion.() -> Boolean, step: () -> Unit) {
    var steps = 0
    while (!hasBegun()) {
        check(steps++ < LONGEST_WAIT_MILLIS / STEP_MILLIS) { "Pip does nothing by himself" }
        step()
    }
}

/** All times have to be multiples of this. */
internal const val STEP_MILLIS = 20
private const val SETTLING_MILLIS = 1_000
private const val LONGEST_WAIT_MILLIS = 90_000
private const val MILLIS_PER_SECOND = 1_000f
