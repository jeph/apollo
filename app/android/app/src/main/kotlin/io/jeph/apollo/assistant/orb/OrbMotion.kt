package io.jeph.apollo.assistant.orb

import io.jeph.apollo.overlay.FRAME_MS
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.sin

internal enum class OrbMood(val drift: Float, val spin: Float, val calm: Boolean = false) {
    RESTING(drift = 0.22f, spin = 0.18f, calm = true),
    LISTENING(drift = 0.45f, spin = 0.37f),
    WORKING(drift = 0.5f, spin = 2.85f),
    SPEAKING(drift = 0.4f, spin = 0.4f),
    UNREAD(drift = 0.22f, spin = 0.18f, calm = true)
}

internal enum class OrbIdle(val roll: Float) {
    STILL(roll = 0f),
    SLOSHING(roll = 0f),
    ROLLING(roll = 1f)
}

internal class OrbMotion {
    var mood = OrbMood.RESTING
        set(value) {
            field = value
            calmSince = null
        }
    var idle = OrbIdle.STILL
    var mirrored = false
        set(value) {
            if (field != value) calmSince = null
            field = value
        }
    var muted = false
        set(value) {
            if (field != value) calmSince = null
            field = value
        }
    var level = 0f
        set(value) {
            field = value.coerceIn(0f, 1f)
        }

    var time = 2f
        private set
    var flow = 3f
        private set
    var swirl = 0.6f
        private set
    var sway = 0f
        private set
    var working = 0f
        private set
    var speaking = 0f
        private set
    var unread = 0f
        private set
    var grey = 0f
        private set
    var facing = 1f
        private set
    val heard get() = listening * (QUIET + (1f - QUIET) * voice)
    val liquid = OrbLiquid()
    val droplet = OrbDroplet()

    private var listening = 0f
    private var voice = 0f
    private var drift = mood.drift
    private var spin = mood.spin
    private var pace = 1f
    private var now = 0L
    private var calmSince: Long? = null
    private val calmMs get() = calmSince?.let { now - it } ?: 0L
    private val idleMs get() = calmMs - SETTLE_MS
    private val sloshMs
        get() = if (idle == OrbIdle.STILL || idleMs < 0) 0L else idleMs % CYCLE_MS - PAUSE_MS

    val nextFrameMs: Long?
        get() = when {
            !liquid.still || droplet.falling -> LIQUID_FRAME_MS
            droplet.moving -> FRAME_MS
            calmMs < SETTLE_MS || sloshMs > 0 -> FRAME_MS
            pace - idle.roll > STILL_PACE || abs(sway) > STILL_SWAY -> FRAME_MS
            idle == OrbIdle.ROLLING -> ROLL_FRAME_MS
            idle == OrbIdle.SLOSHING -> -sloshMs
            else -> null
        }

    fun advance(now: Long, spot: OrbPlace? = null) {
        liquid.advance(spot, now - this.now)
        val seconds = (now - this.now).coerceAtMost(MAX_STEP_MS) / MILLIS_PER_SECOND
        this.now = now
        if (mood.calm && calmSince == null) calmSince = now
        val moodEase = easing(MOOD_RATE, seconds)
        blend(moodEase, easing(VOICE_RATE, seconds))
        droplet.advance(seconds, moodEase)
        rest(moodEase)
        time = (time + pace * seconds) % LOOP
        flow = (flow + drift * pace * seconds) % LOOP
        swirl = (swirl + spin * pace * seconds) % TURN
    }

    fun jumpToMood() {
        blend(1f, 1f)
        settleLive()
        liquid.stop()
        sway = 0f
    }

    /** Leaves nothing of a Live look behind for when the bubble is next drawn. */
    fun settleLive() {
        grey = if (muted) 1f else 0f
        droplet.jumpToEnd()
    }

    private fun rest(ease: Float) {
        val settling = ((SETTLE_MS - calmMs) / SLOWDOWN_MS).coerceIn(0f, 1f)
        val slosh = (sloshMs.toFloat() / SLOSH_MS).coerceIn(0f, 1f)
        val swell = smooth(slosh / SWELL) * smooth((1f - slosh) / (1f - SWELL))
        val side = if (idleMs / CYCLE_MS % 2 == 0L) 1f else -1f
        val stirred = SURGE * maxOf(swell, liquid.stir)
        pace += (maxOf(settling, idle.roll) + stirred - pace) * ease
        sway += (side * SWAY * swell * sin(SWINGS * TURN * slosh) - sway) * ease
    }

    private fun blend(moodEase: Float, voiceEase: Float) {
        listening += (weight(OrbMood.LISTENING) - listening) * moodEase
        working += (weight(OrbMood.WORKING) - working) * moodEase
        speaking += (weight(OrbMood.SPEAKING) - speaking) * moodEase
        unread += (weight(OrbMood.UNREAD) - unread) * moodEase
        grey += ((if (muted) 1f else 0f) - grey) * moodEase
        facing += ((if (mirrored) -1f else 1f) - facing) * moodEase
        drift += (mood.drift - drift) * moodEase
        spin += (mood.spin - spin) * moodEase
        voice += (level - voice) * voiceEase
    }

    private fun weight(target: OrbMood) = if (mood == target) 1f else 0f

    private fun easing(rate: Float, seconds: Float) = 1f - exp(-rate * seconds)

    private fun smooth(x: Float) = (1f - cos(x.coerceIn(0f, 1f) * TURN / 2)) / 2
}

internal const val MILLIS_PER_SECOND = 1_000f
private const val MAX_STEP_MS = 100L
private const val LIQUID_FRAME_MS = 1_000L / 60
private const val ROLL_FRAME_MS = 1_000L / 20
private const val MOOD_RATE = 7f
private const val VOICE_RATE = 12f
private const val QUIET = 0.35f
private const val SETTLE_MS = 4_000L
private const val SLOWDOWN_MS = 1_000f
private const val PAUSE_MS = 8_400L
private const val SLOSH_MS = 2_600L
private const val CYCLE_MS = PAUSE_MS + SLOSH_MS
private const val SWELL = 0.3f
private const val SURGE = 1.8f
private const val SWAY = 0.85f
private const val SWINGS = 1.5f
private const val STILL_PACE = 0.03f
private const val STILL_SWAY = 0.004f
private const val TURN = 2 * PI.toFloat()

// The shader multiplies time and flow by tenths only, so all its waves meet again here.
private const val LOOP = 10 * TURN
