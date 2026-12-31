package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.Fade
import io.jeph.apollo.assistant.orb.MILLIS_PER_SECOND
import io.jeph.apollo.assistant.orb.OrbEdge
import io.jeph.apollo.assistant.orb.OrbLag
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.SILENT
import io.jeph.apollo.assistant.orb.easing
import io.jeph.apollo.assistant.orb.followVoice
import io.jeph.apollo.assistant.orb.pip.hat.HatFit
import io.jeph.apollo.assistant.orb.smooth
import io.jeph.apollo.overlay.FRAME_RATE
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.sin
import kotlin.random.Random

/**
 * What Pip does. The glow says that a call hears the user, and the hands say what is going on.
 * The hands are as at the right edge of the screen, and the painter swaps them for the left one.
 */
internal class PipMotion(random: Random = Random.Default, hat: HatFit? = null) {
    var mood = OrbMood.RESTING
    var edge: OrbEdge? = null
        set(value) {
            field = value
            if (value != null) {
                isRightHanded = value == OrbEdge.RIGHT
                return
            }
            // The hands don't swap on the way into the open assistant.
            idle.hatChange.stop()
            idle.pop.stop()
        }
    private var isRightHanded = true
    var live: BubbleLook? = null
    var userLevel = 0f
        set(value) {
            field = value.coerceIn(0f, 1f)
        }
    var voiceLevel = 0f
        set(value) {
            field = value.coerceIn(0f, 1f)
        }

    /** Until the next frame. */
    var isTouched = false

    private var lastHeard: Long? = null
    private var lastSaid: Long? = null

    /** The call can report the end of a turn before its last word is heard. */
    private val isTalking get() = live != null && lastSaid.isWithin(TALKING_MS)
    private val isListening: Boolean
        get() = isLit && !isTalking &&
            lastHeard.isWithin(if (wand.isWanted) PAUSE_MS else LISTENING_MS)
    private val isLit get() = live?.lit == true
    private val isMuted get() = live?.isQuiet == true
    private val isOnHold get() = live?.isOnHold == true
    private val isWorking get() = live?.isHermesWorking ?: mood.isWorking
    private val hasNews get() = live == null && mood.hasNews

    /** It keeps a straight face as long as it thinks. */
    private val isCheerful get() = hasNews && !isWorking
    private val workFade = Fade { isWorking }
    private val newsFade = Fade { hasNews }
    private val cheerFade = Fade { isCheerful }
    private val lightFade = Fade { isLit }
    private val muteFade = Fade { isMuted }
    private val greyFade = Fade { isOnHold }
    private val listenFade = Fade { isListening }
    private val talkFade = Fade { isTalking }
    private val leftFade = Fade { edge == OrbEdge.LEFT }
    private val rightFade = Fade { edge == OrbEdge.RIGHT }

    /** Swapping hands in the middle of a change of hats would turn it around. */
    private val handFade: Fade = Fade {
        if (idle.hatChange.isPlaying) handed == 1f else isRightHanded
    }
    private val liveFades = listOf(lightFade, muteFade, greyFade, listenFade, talkFade)
    private val fades =
        liveFades + listOf(workFade, newsFade, cheerFade, leftFade, rightFade, handFade)

    val work get() = workFade.shown
    val news get() = newsFade.shown
    val cheer get() = maxOf(cheerFade.shown, wand.joy * (1 - work))
    val light get() = lightFade.shown
    val mute get() = muteFade.shown
    val grey get() = greyFade.shown
    val listening get() = listenFade.shown
    val talking get() = talkFade.shown

    /** From -1 at the left edge of the screen to 1 at the right one, and 0 away from both. */
    val facing get() = rightFade.shown - leftFade.shown

    /** From 0 with the inner hand on the right to 1 with it on the left. */
    val handed get() = handFade.shown
    var heard = 0f
        private set
    var said = 0f
        private set
    val mouth = PipMouth {
        when {
            isCheerful || idle.pop.isGrinning -> MouthShape.GRIN
            isTalking -> MouthShape.TALK
            isMuted -> MouthShape.TIGHT
            isListening -> MouthShape.OH
            isWorking -> MouthShape.HUM
            idle.isGasping -> MouthShape.OH
            else -> null
        }
    }
    val breath get() = (1 + sin(breathing * BREATHS).toFloat()) / 2

    private var isDoubleBlink = false
    private val blinks = Habit(
        length = {
            isDoubleBlink = random.nextFloat() < DOUBLE_BLINKS
            if (isDoubleBlink) SECOND_BLINK + BLINK else BLINK
        },
        pause = { MIN_BLINK_PAUSE + (MAX_BLINK_PAUSE - MIN_BLINK_PAUSE) * random.nextFloat() }
    )
    val idle = PipIdle(random)
    private val wave = PipWave(
        hasNews = { hasNews },
        isChangingHats = { idle.hatChange.isPlaying },
        canChangeHats = { canShowHatChange }
    )

    val wand: PipWand = PipWand { live != null && !isListening && !isOnHold }

    private val blinksNowAndThen get() = rolling && !idle.hasEyes

    /** How far the eyes are shut. */
    val blink get() = maxOf(idle[IdlePart.BLINK], habitualBlink)
    private val habitualBlink
        get() = blinks.elapsed?.let {
            if (isDoubleBlink) maxOf(lid(it), lid(it - SECOND_BLINK)) else lid(it)
        } ?: 0f

    /** It looks away only to think, and less so while somebody talks. */
    private val thinking get() = work * (1 - maxOf(listening, talking))

    /** Which side it looks to while it thinks, from -1 to 1. */
    var aside = 0f
        private set
    val gazeX get() = GAZE * thinking * aside + inward * (idle[IdlePart.GAZE_X] + wand.gazeX)
    val gazeY get() = GAZE * thinking + idle[IdlePart.GAZE_Y] + wand.gazeY
    val rise get() = HOP * said - SEAT + idle[IdlePart.RISE] + wand.rise

    /** 1 with the inner hand on the left and -1 with it on the right. */
    val inward get() = 2 * handed - 1

    /** How far it is turned around to the left, in radians. */
    val spin get() = inward * idle.hatChange.spin

    /** How much lower the body is than when it is round. It breathes at rest. */
    val squash get() = idle[IdlePart.SQUASH] + wand.squash - idle.breath()

    /** How far the head leans to the left, in radians. */
    var lean = 0f
        private set
    val inner = PipHand(PipPose.REST.inner)
    val outer = PipHand(PipPose.REST.outer)

    /** How far the inner hand is turned to the left, in radians. */
    val turn get() = wave.turn

    var hat = hat?.let(::WornHat)
        set(value) {
            field = value
            value?.jump(this)
            idle.hatChange.stop()
            oldHat = null
        }

    /** The one that it takes off while it changes hats. */
    var oldHat: WornHat? = null
        get() = field.takeIf { idle.hatChange.isPlaying }
        private set

    private val lag = OrbLag()
    private var now = 0L
    private var time = 0.0
    private var breathing = 0.0
    private var worked = 0.0
    private var rolling = false

    /** How far it trails behind when it is moved across the screen, with y pointing up. */
    val lagX by lag::x
    val lagY by lag::y

    /** Another hat would spoil what it does. It may also still be on its way to the other edge. */
    val isPerforming
        get() = live != null ||
            isWorking ||
            idle.isPerforming ||
            !lag.still ||
            areFadesMoving ||
            wave.isMakingWay
    private val canShowHatChange
        get() = live == null && !isWorking && rolling && edge != null

    /** It is awake with both hands free, or would change hats without a move anyway. */
    val isReadyForHat get() = !rolling || (!idle.isAsleep && wave.raised == 0f)
    private val areFadesMoving get() = wave.moving || fades.any { it.moving }
    private val changing get() = mouth.moving || idle.hatChange.isPlaying ||
        idle.pop.isPlaying || areFadesMoving || wand.moving
    private val lively
        get() = changing ||
            maxOf(work, listening, talking) > 0f ||
            maxOf(abs(heard - userShown), abs(said - voiceShown)) > SILENT ||
            blinks.elapsed != null ||
            wave.isWaving ||
            wand.isOut ||
            idle.moving ||
            hat?.motion?.moving == true
    private val userShown get() = if (isLit) userLevel else 0f
    private val voiceShown get() = if (isTalking) voiceLevel else 0f

    /** Frames per second, or null once it stands still. */
    val frameRate: Int?
        get() = when {
            !lag.still || changing -> MOVING_FRAME_RATE
            lively -> FRAME_RATE
            !rolling -> null
            light > 0f -> LISTENING_FRAME_RATE
            idle.isAsleep -> SLEEP_FRAME_RATE
            idle.rest > 0f -> BREATH_FRAME_RATE
            else -> REST_FRAME_RATE
        }
    val settled get() = lag.still && !lively
    private var wasSettled = true

    fun advance(now: Long, spot: OrbPlace?, rolling: Boolean) {
        val elapsed = now - this.now
        this.now = now
        this.rolling = rolling
        // Nothing was drawn meanwhile, so whatever starts now starts from here.
        val step = if (wasSettled) MILLIS_PER_SECOND / FRAME_RATE else elapsed.toFloat()
        val seconds = step.coerceAtMost(MAX_STEP_MS.toFloat()) / MILLIS_PER_SECOND
        if (isLit && userLevel > SPEECH) lastHeard = now
        if (voiceLevel > SILENT) lastSaid = now
        val ease = easing(FADE_RATE, seconds)
        fades.forEach { it.advance(ease) }
        wave.advance(elapsed / MILLIS_PER_SECOND, ease, rolling)
        wand.advance(elapsed / MILLIS_PER_SECOND, seconds)
        heard = followVoice(heard, userShown, seconds)
        said = followVoice(said, voiceShown, seconds)
        mouth.follow(voiceShown, seconds)
        lag.advance(spot, elapsed)
        val isCalm = live == null && mood == OrbMood.RESTING && rolling
        idle.advance(
            elapsed / MILLIS_PER_SECOND,
            ease,
            isAtRest = isCalm && lag.still,
            isDisturbed = isCalm && (isTouched || !lag.still)
        )
        isTouched = false
        time += seconds
        worked = if (work > 0f) worked + seconds else 0.0
        if (rolling) breathing += elapsed.coerceAtMost(MAX_STEP_MS) / MILLIS_PER_SECOND
        if (blinksNowAndThen) {
            blinks.advance(elapsed / MILLIS_PER_SECOND)
        } else {
            blinks.finish(seconds)
        }
        pose()
        oldHat?.follow(this, spot, seconds, idle.hatChange.takenOff)
        hat?.follow(this, spot, seconds, idle.hatChange.putOn)
        wasSettled = settled
    }

    /**
     * Shows how it changes from the [old] hat to the one that it wears by now. It only does that
     * where the user can watch it and nothing else goes on.
     */
    fun changeHats(old: HatFit?): Boolean {
        if (!canShowHatChange || !isReadyForHat) return false
        wave.hatChangeStarts()
        oldHat = old?.let(::WornHat)?.also { it.jump(this) }
        idle.hatChange.start(old, hat?.fit)
        return true
    }

    /** Wakes up with a start, or finishes its wave and takes the hand down. */
    fun getReadyForHat() {
        if (idle.isAsleep) isTouched = true else wave.makeWay()
    }

    fun jumpToMood() {
        lastHeard = null
        lastSaid = null
        heard = 0f
        said = 0f
        mouth.jump()
        worked = 0.0
        fades.forEach(Fade::jump)
        blinks.stop()
        wave.jump()
        wand.jump()
        idle.jump()
        lag.stop()
        rolling = false
        pose()
        oldHat = null
        hat?.jump(this)
    }

    /** Leaves nothing of a Live look behind for when the bubble is next drawn. */
    fun settleLive() {
        lastHeard = null
        lastSaid = null
        liveFades.forEach(Fade::jump)
        wand.jump()
        idle.pop.stop()
    }

    private fun pose() {
        val glance = worked * GLANCES
        val side = if (floor(glance) % 2 == 0.0) -1f else 1f
        aside = side * (2 * smooth((glance - floor(glance)).toFloat() / GLANCE_SHARE) - 1)
        lean = LEAN * (work * aside + thinking * facing + listening * swing(NOD)) +
            TALKING_LEAN * talking * swing(SWAY) -
            DRAGGED_LEAN * lag.x +
            inward * (idle[IdlePart.LEAN] + wand.lean)
        poseHands()
    }

    private fun poseHands() {
        val gesture = GESTURE * said
        val covering = mute * (1 - work) * (1 - talking)
        val turned = abs(facing)
        inner.apply {
            rest(turned)
            reach(PipPose.THINK.inner, work)
            reach(PipPose.WAVE.inner, wave.raised, wave.besideX, wave.besideY)
            reach(PipPose.CAST.inner, wand.shown, wand.besideX, wand.besideY)
            reach(PipPose.LISTEN.inner, listening, -NUDGE * heard, NUDGE * heard)
            reach(
                PipPose.TALK.inner,
                talking,
                -SPREAD * said,
                gesture * (1 + swing(GESTURES))
            )
            reach(PipPose.COVER_EARS.inner, covering * (1 - wand.shown))
            reach(PipPose.STRETCH.inner, idle[IdlePart.HANDS_RAISED])
            reach(PipPose.RUB_EYE.inner, idle[IdlePart.RUB])
            shift(idle[IdlePart.INNER_X], idle[IdlePart.INNER_Y])
            moveAlong(outward = -1f)
        }
        outer.apply {
            rest(turned)
            // Below the mouth, which opens while it talks.
            reach(
                PipPose.THINK.outer,
                work,
                ASIDE_WIDTH * aside * thinking + 2 * SPREAD * talking,
                tap() - TAP * talking
            )
            reach(
                PipPose.TALK.outer,
                talking * (1 - work),
                SPREAD * said,
                gesture * (1 + swing(GESTURES, ahead = PI / 2))
            )
            reach(PipPose.COVER_EARS.outer, covering)
            reach(PipPose.STRETCH.outer, idle[IdlePart.HANDS_RAISED])
            moveAlong(outward = 1f)
        }
    }

    /** Two taps on the chin and a pause. */
    private fun tap(): Float {
        val beat = (worked * TAP_ROUNDS % 1 * BEATS).toFloat()
        return TAP * (bump(beat - 1) + bump(beat - 2))
    }

    /** Goes where the rest of the body takes it. */
    private fun PipHand.moveAlong(outward: Float) {
        val breath = idle.breath(ago = HAND_DELAY)
        shift(
            outward * (idle[IdlePart.HANDS_APART] + HANDS_SPREAD * breath) +
                idle[IdlePart.HANDS_ASIDE],
            idle[IdlePart.HANDS_UP] + breath
        )
        follow(HANDS_LEAN * idle[IdlePart.LEAN], squash)
        orbit(idle.hatChange.spin)
        shift(TRAIL * lag.x * inward, TRAIL * lag.y)
    }

    private fun swing(speed: Double, ahead: Double = 0.0) = sin(time * speed + ahead).toFloat()

    private fun Long?.isWithin(gap: Long) = this != null && now - this < gap
}

private fun bump(x: Float) = exp(-x * x / TAP_WIDTH)

internal const val MOVING_FRAME_RATE = 60
private const val LISTENING_FRAME_RATE = 20
private const val REST_FRAME_RATE = 4

/** It breathes so slowly that a frame moves it by less than a pixel. */
private const val BREATH_FRAME_RATE = 8

/** The z's are faster than its breath. */
private const val SLEEP_FRAME_RATE = 15

private const val MAX_STEP_MS = 100L

/** Per second. A change of look takes a bit more than half a second. */
private const val FADE_RATE = 10f

/** Quieter sounds are more often the room than the user. */
private const val SPEECH = 0.25f

// Long enough for the hands to stay where they are between two sentences.
private const val LISTENING_MS = 900L
private const val TALKING_MS = 800L

/** Longer than between two words. It is enough for the hand to leave the ear for the wand. */
private const val PAUSE_MS = 350L

// Speeds are in radians per second, and distances in radii of the bubble.
private const val HAND_DELAY = 0.5f
private const val HANDS_SPREAD = 0.3f
private const val HANDS_LEAN = 0.55f
private const val HOP = 0.05f

/** It sits a little low, which leaves room for a raised hand. */
private const val SEAT = 0.06f

private const val GAZE = 0.15f
private const val GLANCES = 0.62
private const val GLANCE_SHARE = 0.13f
private const val ASIDE_WIDTH = 0.06f

private const val TAP_ROUNDS = 0.42
private const val BEATS = 6
private const val TAP = 0.05f
private const val TAP_WIDTH = 0.08f

private const val LEAN = 0.1f
private const val TALKING_LEAN = 0.05f
private const val NOD = 1.2
private const val SWAY = 2.3

private const val NUDGE = 0.04f
private const val SPREAD = 0.08f
private const val GESTURE = 0.225f
private const val GESTURES = 3.0

private const val SECOND_BLINK = 0.3f
private const val DOUBLE_BLINKS = 0.3f
private const val MIN_BLINK_PAUSE = 2f
private const val MAX_BLINK_PAUSE = 5f

// How far it leans back and its hands trail behind when it is moved.
private const val DRAGGED_LEAN = 1.2f
private const val TRAIL = 1.6f
