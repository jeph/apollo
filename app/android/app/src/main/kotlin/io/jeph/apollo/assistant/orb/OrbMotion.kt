package io.jeph.apollo.assistant.orb

import io.jeph.apollo.overlay.FRAME_RATE
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.random.Random

internal enum class OrbMood(val drift: Float, val spin: Float, val calm: Boolean = false) {
    RESTING(drift = 0.22f, spin = 0.18f, calm = true),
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
    var lit = false
        set(value) {
            if (field != value) calmSince = null
            field = value
        }

    /** How loud the user and the voice are, from 0 to 1. Both can talk at once. */
    var userLevel = 0f
        set(value) {
            field = value.coerceIn(0f, 1f)
        }
    var voiceLevel = 0f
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
    var unread = 0f
        private set
    var grey = 0f
        private set
    var lantern = 0f
        private set
    var facing = 1f
        private set
    val heard get() = lantern * user
    val said get() = speaking * voice
    val liquid = OrbLiquid()
    val droplet = OrbDroplet()
    private val fidgets = OrbFidgets(random)

    private var speaking = 0f
    private var user = 0f
    private var voice = 0f
    private var lastWord: Long? = null
    private var drift = mood.drift
    private var spin = mood.spin
    private var pace = 1f
    private var now = 0L
    private var calmSince: Long? = null
    private val calmMs get() = calmSince?.let { now - it } ?: 0L
    val settled get() = calmMs >= SETTLE_MS
    private val loudness get() = maxOf(heard, said)
    private val sounding get() = loudness > SILENT
    private val stretch get() = SPEECH_STRETCH * said - SPEECH_REST
    private val roll get() = if (rolling) 1f else 0f
    private val lively
        get() = droplet.moving || fidgets.moving || pace - roll > STILL_PACE ||
            abs(sway) > STILL_SWAY

    /** Frames per second, or null once the bubble stands still. */
    val frameRate: Int?
        get() = when {
            !liquid.still || droplet.falling -> LIQUID_FRAME_RATE
            !settled || lively -> FRAME_RATE
            rolling -> ROLL_FRAME_RATE
            else -> null
        }

    fun advance(now: Long, spot: OrbPlace? = null) {
        if (mood == OrbMood.SPEAKING && voiceLevel > SILENT) lastWord = now
        liquid.advance(spot, now - this.now, if (saysWords(now)) stretch else null)
        val seconds = (now - this.now).coerceAtMost(MAX_STEP_MS) / MILLIS_PER_SECOND
        this.now = now
        val moodEase = easing(MOOD_RATE, seconds)
        blend(moodEase)
        user = follow(user, userLevel, seconds)
        voice = follow(voice, voiceLevel, seconds)
        if (sounding) calmSince = null
        if (mood.calm && calmSince == null) calmSince = now
        droplet.advance(seconds, moodEase)
        if (rolling && settled) fidgets.advance(seconds) else fidgets.stop()
        rest(moodEase)
        time = (time + pace * seconds) % LOOP
        val stirred = (pace + VOICE_SURGE * loudness) * seconds
        flow = (flow + drift * stirred) % LOOP
        swirl = (swirl + spin * stirred) % TURN
    }

    fun jumpToMood() {
        blend(1f)
        user = 0f
        voice = 0f
        lastWord = null
        calmSince = null
        settleLive()
        liquid.stop()
        fidgets.stop()
        sway = 0f
    }

    /** Leaves nothing of a Live look behind for when the bubble is next drawn. */
    fun settleLive() {
        grey = if (muted) 1f else 0f
        lantern = if (lit) 1f else 0f
        droplet.jumpToEnd()
    }

    private fun rest(ease: Float) {
        val settling = ((SETTLE_MS - calmMs) / SLOWDOWN_MS).coerceIn(0f, 1f)
        val stirred = maxOf(fidgets.surge, STIR_SURGE * liquid.stir)
        pace += (maxOf(settling, roll) + stirred - pace) * ease
        sway += (fidgets.sway - sway) * ease
    }

    /** The call reports the end of a turn seconds after its last word, so this goes by the sound. */
    private fun saysWords(now: Long) =
        mood == OrbMood.SPEAKING && lastWord?.let { now - it < WORD_GAP_MS } == true

    private fun follow(shown: Float, level: Float, seconds: Float) =
        shown + (level - shown) * easing(
            if (level > shown) VOICE_RISE_RATE else VOICE_FALL_RATE,
            seconds
        )

    private fun blend(moodEase: Float) {
        working += (weight(OrbMood.WORKING) - working) * moodEase
        speaking += (weight(OrbMood.SPEAKING) - speaking) * moodEase
        unread += (weight(OrbMood.UNREAD) - unread) * moodEase
        grey += ((if (muted) 1f else 0f) - grey) * moodEase
        lantern += ((if (lit) 1f else 0f) - lantern) * moodEase
        facing += ((if (mirrored) -1f else 1f) - facing) * moodEase
        drift += (mood.drift - drift) * moodEase
        spin += (mood.spin - spin) * moodEase
    }

    private fun weight(target: OrbMood) = if (mood == target) 1f else 0f

    private fun easing(rate: Float, seconds: Float) = 1f - exp(-rate * seconds)
}

internal const val MILLIS_PER_SECOND = 1_000f
private const val MAX_STEP_MS = 100L
private const val LIQUID_FRAME_RATE = 60
private const val ROLL_FRAME_RATE = 20
private const val MOOD_RATE = 7f
private const val VOICE_RISE_RATE = 24f
private const val VOICE_FALL_RATE = 14f
private const val VOICE_SURGE = 2.5f
private const val SILENT = 0.02f
private const val WORD_GAP_MS = 200L

// As the logarithm of how much taller the bubble is, which is wide and flat between the words.
private const val SPEECH_STRETCH = 0.53f
private const val SPEECH_REST = 0.16f
private const val SETTLE_MS = 4_000L
private const val SLOWDOWN_MS = 1_000f
private const val STIR_SURGE = 1.8f
private const val STILL_PACE = 0.03f
private const val STILL_SWAY = 0.004f
private const val TURN = 2 * PI.toFloat()

// The shader multiplies time and flow by tenths only, so all its waves meet again here.
private const val LOOP = 10 * TURN
