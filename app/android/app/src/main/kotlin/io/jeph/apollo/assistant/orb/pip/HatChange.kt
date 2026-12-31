package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.pip.hat.HatFit
import io.jeph.apollo.assistant.orb.pip.hat.HatPose
import kotlin.random.Random

/** Plays one of the ways to change hats, a random one every time. */
internal class HatChange(private val random: Random) {
    var move: HatMove? = null
        private set

    private val clock = MoveClock()
    private val seconds get() = clock.seconds
    val isPlaying get() = move != null
    val takenOff get() = move?.takenOff?.at(seconds)
    val putOn get() = if (isPlaying) move?.putOn?.at(seconds) else HatPose.WORN
    val stars get() = move?.stars?.at(seconds)?.takeIf { it in 0f..1f }

    /** How far Pip is turned around to the left, in radians. */
    var spin = 0f
        private set

    /** In radians per second. */
    var spinSpeed = 0f
        private set

    fun start(old: HatFit?, new: HatFit?) {
        val canThrow = listOfNotNull(old, new).all(HatFit::isOnePiece)
        start(HatMove.entries.filter { canThrow || it != HatMove.TOSS }.random(random))
    }

    fun start(move: HatMove) {
        stop()
        this.move = move
    }

    fun advance(seconds: Float) {
        val move = move ?: return
        clock.advance(seconds)
        if (clock.seconds >= move.seconds) return stop()
        val turned = move.spin.at(clock.seconds)
        spinSpeed = if (seconds > 0f) (turned - spin) / seconds else 0f
        spin = turned
    }

    fun stop() {
        move = null
        clock.reset()
        spin = 0f
        spinSpeed = 0f
    }

    fun pose(jolts: FloatArray) {
        move?.tracks?.forEach { jolts.add(it, seconds) }
    }
}
