package io.jeph.apollo.assistant.orb

import io.jeph.apollo.overlay.FRAME_RATE
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.random.Random

internal enum class OrbMood(val drift: Float, val spin: Float, val calm: Boolean = false) {
    RESTING(drift = 0.22f, spin = 0.18f, calm = true),
    LISTENING(drift = 0.45f, spin = 0.37f),
    WORKING(drift = 0.5f, spin = 2.85f),
    SPEAKING(drift = 0.4f, spin = 0.4f),
    UNREAD(drift = 0.22f, spin = 0.18f, calm = true)
}

internal class OrbMotion(random: Random = Random.Default) {
    var mood = OrbMood.RESTING
        set(value) {
            field = value
            calmSince = null
        }

    /** Keeps the colours rolling at rest. */
    var rolling = false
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
    private val fidgets = OrbFidgets(random)

    private var listening = 0f
    private var voice = 0f
    private var drift = mood.drift
    private var spin = mood.spin
    private var pace = 1f
    private var now = 0L
    private var calmSince: Long? = null
    private val calmMs get() = calmSince?.let { now - it } ?: 0L
    private val settled get() = calmMs >= SETTLE_MS
    private val roll get() = if (rolling) 1f else 0f
    private val lively
        get() = droplet.moving || fidgets.moving || pace - roll > STILL_PACE ||
            maxOf(abs(sway), abs(liquid.tall)) > STILL_SHAPE

    /** Frames per second, or null once the bubble stands still. */
    val frameRate: Int?
        get() = when {
            !liquid.still || droplet.falling -> LIQUID_FRAME_RATE
            !settled || lively -> FRAME_RATE
            rolling -> ROLL_FRAME_RATE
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
        // The sheet, which moves the bubble itself, also frames it too tightly for a stretch.
        val stretches = spot != null
        if (rolling && settled) fidgets.advance(seconds, stretches) else fidgets.stop()
        rest(moodEase)
        liquid.tall += (fidgets.tall - liquid.tall) * easing(SHAPE_RATE, seconds)
        time = (time + pace * seconds) % LOOP
        flow = (flow + drift * pace * seconds) % LOOP
        swirl = (swirl + spin * pace * seconds) % TURN
    }

    fun jumpToMood() {
        blend(1f, 1f)
        settleLive()
        liquid.stop()
        fidgets.stop()
        sway = 0f
    }

    /** Leaves nothing of a Live look behind for when the bubble is next drawn. */
    fun settleLive() {
        grey = if (muted) 1f else 0f
        droplet.jumpToEnd()
    }

    private fun rest(ease: Float) {
        val settling = ((SETTLE_MS - calmMs) / SLOWDOWN_MS).coerceIn(0f, 1f)
        val stirred = maxOf(fidgets.surge, STIR_SURGE * liquid.stir)
        pace += (maxOf(settling, roll) + stirred - pace) * ease
        sway += (fidgets.sway - sway) * ease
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
}

internal const val MILLIS_PER_SECOND = 1_000f
private const val MAX_STEP_MS = 100L
private const val LIQUID_FRAME_RATE = 60
private const val ROLL_FRAME_RATE = 20
private const val MOOD_RATE = 7f
private const val VOICE_RATE = 12f
private const val SHAPE_RATE = 20f
private const val QUIET = 0.35f
private const val SETTLE_MS = 4_000L
private const val SLOWDOWN_MS = 1_000f
private const val STIR_SURGE = 1.8f
private const val STILL_PACE = 0.03f
private const val STILL_SHAPE = 0.004f
private const val TURN = 2 * PI.toFloat()

// The shader multiplies time and flow by tenths only, so all its waves meet again here.
private const val LOOP = 10 * TURN
