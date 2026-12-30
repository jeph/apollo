package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.pip.hat.HatFit
import io.jeph.apollo.assistant.orb.pip.hat.HatPose
import kotlin.random.Random

/** Plays one of the ways to change hats, a random one every time. */
internal class HatChange(private val random: Random) {
    var move: HatMove? = null
        private set

    /** The time before its first frame doesn't count, however long that was. */
    private var elapsed: Float? = null
    private val seconds get() = elapsed ?: 0f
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
        val now = elapsed?.plus(seconds.coerceAtMost(LONGEST_STEP)) ?: 0f
        if (now >= move.seconds) return stop()
        elapsed = now
        val turned = move.spin.at(now)
        spinSpeed = if (seconds > 0f) (turned - spin) / seconds else 0f
        spin = turned
    }

    fun stop() {
        move = null
        elapsed = null
        spin = 0f
        spinSpeed = 0f
    }

    fun pose(jolts: FloatArray) {
        move?.tracks?.forEach { jolts.add(it, seconds) }
    }
}

/** A device that is busy shows the whole move a little slower and not only its end. */
private const val LONGEST_STEP = 0.1f
