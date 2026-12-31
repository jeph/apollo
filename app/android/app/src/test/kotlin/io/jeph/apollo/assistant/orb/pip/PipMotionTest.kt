package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
import io.jeph.apollo.assistant.orb.OrbEdge
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.overlay.FRAME_RATE
import kotlin.math.abs
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PipMotionTest {
    private val clocks = mutableMapOf<PipMotion, Long>()

    @Test
    fun shouldRaiseAHandForNews() {
        val pip = pip().apply { mood = OrbMood.UNREAD }

        pip.run(2_000)

        assertTrue("hand at ${pip.inner.y}", pip.inner.y > 0.5f)
    }

    @Test
    fun shouldWaveBrieflyAndThenHoldTheHandStill() {
        val pip = pip().apply { mood = OrbMood.UNREAD }
        pip.run(1_000)

        val waving = pip.handTravel(300)
        pip.run(500)
        val holding = pip.handTravel(1_000)

        assertTrue("moved by $waving", waving > 0.03f)
        assertEquals(0f, holding, 0.005f)
    }

    @Test
    fun shouldPutAHandOnItsChinWheneverHermesWorks() {
        val inText = pip().apply { mood = OrbMood.WORKING }
        val inACall = pip().apply { live = BubbleLook(LiveLook.LISTENING, isHermesWorking = true) }

        inText.run(3_000)
        inACall.run(3_000)

        assertTrue("hand at ${inText.outer.x}", abs(inText.outer.x) < 0.1f)
        assertEquals(inText.outer.x to inText.outer.y, inACall.outer.x to inACall.outer.y)
    }

    @Test
    fun shouldWaveWithOneHandAndTapItsChinWithTheOtherWhileItWorksWithNews() {
        val thinking = pip().apply { mood = OrbMood.WORKING }
        val both = pip().apply { mood = OrbMood.WORKING_UNREAD }
        thinking.run(1_000)
        both.run(1_000)

        val waving = both.handTravel(300)
        thinking.run(300)

        assertTrue("moved by $waving", waving > 0.03f)
        assertTrue("hand at ${both.inner.y}", both.inner.y > 0.5f)
        assertEquals(thinking.outer.x to thinking.outer.y, both.outer.x to both.outer.y)
    }

    @Test
    fun shouldTurnPinkForNewsButOnlyCheerOnceItStopsThinking() {
        val pip = pip().apply { mood = OrbMood.WORKING_UNREAD }

        pip.run(2_000)
        val busy = pip.news to pip.cheer
        val glance = pip.gazeY
        pip.mood = OrbMood.UNREAD
        pip.run(2_000)

        assertEquals(1f to 0f, busy)
        assertTrue("looked up by $glance", glance > 0.1f)
        assertEquals(1f to 1f, pip.news to pip.cheer)
    }

    @Test
    fun shouldGoBackToThinkingOnceTheNewsIsRead() {
        val thinking = pip().apply { mood = OrbMood.WORKING }
        val pip = pip().apply { mood = OrbMood.WORKING_UNREAD }
        thinking.run(3_000)
        pip.run(3_000)

        pip.mood = OrbMood.WORKING
        thinking.run(2_000)
        pip.run(2_000)

        assertEquals(0f, pip.news, 0f)
        assertEquals(thinking.inner.x to thinking.inner.y, pip.inner.x to pip.inner.y)
        assertEquals(thinking.outer.x to thinking.outer.y, pip.outer.x to pip.outer.y)
    }

    @Test
    fun shouldGlowOnlyWhileTheCallHearsTheUser() {
        val glow = LiveLook.entries.associateWith { look ->
            pip().apply { live = BubbleLook(look, isHermesWorking = false) }
                .apply { run(2_000) }.light
        }

        assertEquals(
            mapOf(
                LiveLook.RESTING to 0f,
                LiveLook.LISTENING to 1f,
                LiveLook.TALKING to 1f,
                LiveLook.RESULT_NEXT to 1f
            ),
            glow
        )
        assertEquals(0f, muted(LiveLook.LISTENING).apply { run(2_000) }.light, 0f)
    }

    @Test
    fun shouldListenWhileTheUserTalksAndShortlyAfter() {
        val pip = inCall(LiveLook.LISTENING)
        pip.userLevel = 0.6f
        pip.run(1_000)
        val during = pip.listening
        pip.userLevel = 0f
        pip.run(500)
        val betweenWords = pip.listening
        pip.run(2_000)

        assertEquals(
            listOf(1f, 1f, 0f),
            listOf(during, betweenWords, pip.listening)
        )
    }

    @Test
    fun shouldNotTakeAQuietRoomForTheUser() {
        val pip = inCall(LiveLook.LISTENING)
        pip.userLevel = 0.15f

        pip.run(1_000)

        assertEquals(0f, pip.listening, 0f)
    }

    @Test
    fun shouldListenWithOneHandAndThinkWithTheOther() {
        val pip = inCall(LiveLook.LISTENING, isHermesWorking = true)
        pip.userLevel = 0.6f

        pip.run(2_000)

        assertTrue("ear hand at ${pip.inner.y}", pip.inner.y > 0f)
        assertTrue("chin hand at ${pip.outer.y}", pip.outer.y < -0.4f)
        assertEquals("looks at the user", 0f, pip.gazeY, 0f)
    }

    @Test
    fun shouldTalkOnlyWhileTheVoiceIsHeardAlthoughItsTurnGoesOn() {
        val pip = inCall(LiveLook.TALKING)
        pip.voiceLevel = 0.8f
        pip.run(1_000)
        val during = pip.talking
        pip.voiceLevel = 0f
        pip.run(2_000)

        assertEquals(1f to 0f, during to pip.talking)
    }

    @Test
    fun shouldTalkUntilTheLastWordIsHeardAlthoughItsTurnIsOver() {
        val afterTurns = listOf(
            BubbleLook(LiveLook.LISTENING, isHermesWorking = false),
            BubbleLook(LiveLook.RESULT_NEXT, isHermesWorking = false),
            BubbleLook(LiveLook.RESTING, isHermesWorking = false, isMuted = true)
        )

        val lastWords = afterTurns.map { afterTurn ->
            val pip = inCall(LiveLook.TALKING)
            pip.voiceLevel = 0.8f
            pip.userLevel = 0.6f
            pip.run(1_000)
            pip.live = afterTurn
            pip.run(1_000)
            Triple(pip.talking, pip.listening, pip.said > 0.79f)
        }

        assertEquals(List(3) { Triple(1f, 0f, true) }, lastWords)
    }

    @Test
    fun shouldOpenItsMouthWithTheFirstWord() {
        val pip = inCall(LiveLook.TALKING)
        pip.run(2_000)
        pip.voiceLevel = 0.8f

        pip.run(100)

        assertTrue("open by ${pip.mouth.opening}", pip.mouth.opening > 0.8f)
    }

    @Test
    fun shouldNearlyShutItsMouthBetweenSyllables() {
        val pip = inCall(LiveLook.TALKING)
        pip.speakSyllables(count = 4, loud = 0.8f, quiet = 0.3f)

        val openings = pip.speakSyllables(count = 4, loud = 0.8f, quiet = 0.3f)

        assertEquals(
            List(4) { true to true },
            openings.map { (loud, quiet) ->
                (loud > 0.8f) to (quiet < 0.35f)
            }
        )
    }

    @Test
    fun shouldOpenItsMouthAsFarForQuietWordsAfterLoudOnes() {
        val pip = inCall(LiveLook.TALKING)
        pip.speakSyllables(count = 4, loud = 1f, quiet = 0.4f)
        pip.speakSyllables(count = 5, loud = 0.3f, quiet = 0.1f)

        val openings = pip.speakSyllables(count = 4, loud = 0.3f, quiet = 0.1f)

        assertTrue("open by $openings", openings.all { (loud, _) -> loud > 0.8f })
    }

    @Test
    fun shouldHardlyOpenItsMouthForFaintNoise() {
        val pip = inCall(LiveLook.TALKING)
        pip.voiceLevel = 0.03f

        pip.run(3_000)

        assertEquals(0f, pip.mouth.opening, 0.05f)
    }

    @Test
    fun shouldHaveAMouthForEverythingItDoes() {
        val pips = mapOf(
            "rests" to pip(),
            "has news" to pip().apply { mood = OrbMood.UNREAD },
            "works" to pip().apply { mood = OrbMood.WORKING },
            "works with news" to pip().apply { mood = OrbMood.WORKING_UNREAD },
            "listens" to inCall(LiveLook.LISTENING, isHermesWorking = true)
                .apply { userLevel = 0.6f },
            "talks" to inCall(LiveLook.TALKING).apply { voiceLevel = 0.8f },
            "is muted" to muted(LiveLook.RESTING, isHermesWorking = true),
            "talks while muted" to muted(LiveLook.TALKING).apply { voiceLevel = 0.8f }
        )

        val shapes = pips.mapValues { (_, pip) ->
            pip.run(1_000)
            MouthShape.entries.associateWith { pip.mouth[it] }.filterValues { it > 0f }
        }

        assertEquals(
            mapOf(
                "rests" to emptyMap(),
                "has news" to mapOf(MouthShape.GRIN to 1f),
                "works" to mapOf(MouthShape.HUM to 1f),
                "works with news" to mapOf(MouthShape.HUM to 1f),
                "listens" to mapOf(MouthShape.OH to 1f),
                "talks" to mapOf(MouthShape.TALK to 1f),
                "is muted" to mapOf(MouthShape.TIGHT to 1f),
                "talks while muted" to mapOf(MouthShape.TALK to 1f)
            ),
            shapes
        )
    }

    @Test
    fun shouldMoveItsMouthFromShapeToShapeLongBeforeItsHandsArrive() {
        val pip = pip().apply { mood = OrbMood.WORKING }
        pip.run(1_000)
        pip.mood = OrbMood.UNREAD

        val moves = pip.record(120) { it.mouth[MouthShape.HUM] to it.mouth[MouthShape.GRIN] }

        assertTrue("moved in $moves", moves.count { (_, grin) -> grin in 0.1f..0.9f } >= 3)
        moves.forEach { (hum, grin) -> assertEquals(1f, hum + grin, 0.01f) }
        assertTrue("moved in $moves", moves.last().second > 0.9f)
        assertTrue("hands moved by ${pip.news}", pip.news < 0.5f)
    }

    @Test
    fun shouldDrawNothingMoreOnceItsMouthHasMovedForASilentMute() {
        val pip = inCall(LiveLook.LISTENING)
        pip.run(1_000)
        pip.live = BubbleLook(LiveLook.RESTING, isHermesWorking = false, isMuted = true)

        pip.run(2_000, rolling = false)

        assertEquals(1f, pip.mouth[MouthShape.TIGHT], 0f)
        assertNull(pip.frameRate)
    }

    @Test
    fun shouldKeepItsColorWhileMutedAndLoseItOnHold() {
        val muted = muted(LiveLook.RESTING)
        val onHold = pip().apply {
            live = BubbleLook(LiveLook.RESTING, isHermesWorking = false, isOnHold = true)
        }

        muted.run(2_000)
        onHold.run(2_000)

        assertEquals(1f to 0f, muted.mute to muted.grey)
        assertEquals(1f to 1f, onHold.mute to onHold.grey)
    }

    @Test
    fun shouldStopTalkingWhenTheCallEnds() {
        val pip = inCall(LiveLook.TALKING)
        pip.voiceLevel = 0.8f
        pip.run(1_000)
        pip.live = null

        pip.run(1_000)

        assertEquals(0f, pip.talking, 0f)
        assertEquals(0f, pip.said, 0.01f)
        assertEquals(0f, pip.mouth.opening, 0.01f)
    }

    @Test
    fun shouldNotListenToTheEchoOfTheVoice() {
        val pip = inCall(LiveLook.TALKING)
        pip.voiceLevel = 0.8f
        pip.userLevel = 0.6f

        pip.run(1_000)

        assertEquals(0f, pip.listening, 0f)
    }

    @Test
    fun shouldCoverBothEarsWhenMutedUnlessHermesWorks() {
        val idle = muted(LiveLook.RESTING)
        val working = muted(LiveLook.RESTING, isHermesWorking = true)

        idle.run(2_000)
        working.run(2_000)

        assertTrue(minOf(idle.inner.y, idle.outer.y) > 0f)
        assertTrue(maxOf(working.inner.y, working.outer.y) < -0.4f)
    }

    @Test
    fun shouldTalkWithItsHandsWhileMutedAndThenCoverItsEarsAgain() {
        val pip = muted(LiveLook.TALKING)
        pip.voiceLevel = 0.8f
        pip.run(2_000)
        val during = Triple(pip.mute, pip.talking, pip.inner.y < 0.05f)
        pip.voiceLevel = 0f

        pip.run(2_000)

        assertEquals(Triple(1f, 1f, true), during)
        assertTrue("hand at ${pip.inner.y}", pip.inner.y > 0.05f)
    }

    @Test
    fun shouldFlickItsWandOnceAndPutItAwayWhenNothingFollows() {
        val pip = inCall(LiveLook.LISTENING)
        pip.run(1_000)

        pip.wand.cast()
        val angles = pip.record(1_000) { it.wand.angle }
        val out = pip.wand.shown
        pip.run(2_500)

        assertTrue("turned by ${angles.max() - angles.min()}", angles.max() - angles.min() > 1.3f)
        assertEquals(1f to 0f, out to pip.wand.shown)
        assertTrue(!pip.wand.isOut)
    }

    @Test
    fun shouldPutItsWandAwayOnADeviceThatHasBeenOnForAYear() {
        val pip = inCall(LiveLook.LISTENING)
        clocks[pip] = 365L * 24 * 60 * 60 * 1_000

        pip.wand.cast()
        pip.run(3_500)

        assertTrue(!pip.wand.isOut)
    }

    @Test
    fun shouldOnlyNodWithItsWandForWhatFollowsShortlyAfter() {
        val pip = inCall(LiveLook.LISTENING)
        pip.wand.cast()
        pip.run(1_000)

        pip.wand.cast()
        val angles = pip.record(1_000) { it.wand.angle }

        val turned = angles.max() - angles.min()
        assertTrue("turned by $turned", turned > 0.2f && turned < 0.6f)
    }

    @Test
    fun shouldPutItsWandAwayToListen() {
        val pip = inCall(LiveLook.LISTENING)
        pip.wand.cast()
        pip.run(500)

        pip.userLevel = 0.8f
        pip.run(1_000)
        val during = pip.wand.shown to pip.listening
        pip.userLevel = 0f
        pip.run(700)

        assertEquals(0f to 1f, during)
        assertEquals("came back without a reason", 0f, pip.wand.shown, 0f)
    }

    @Test
    fun shouldFlickItsWandOnceTheUserPausesIfSkydiveActedMeanwhile() {
        val pip = inCall(LiveLook.LISTENING)
        pip.userLevel = 0.8f
        pip.run(1_000)

        pip.wand.cast()
        pip.run(1_000)
        val during = pip.wand.shown
        pip.userLevel = 0f
        pip.run(600)

        assertEquals(0f, during, 0f)
        assertTrue("shown by ${pip.wand.shown}", pip.wand.shown > 0.8f)
        assertTrue("hand at ${pip.inner.y}", pip.inner.y < 0.1f)
    }

    @Test
    fun shouldForgetWhatSkydiveDidIfTheUserKeepsTalking() {
        val pip = inCall(LiveLook.LISTENING)
        pip.userLevel = 0.8f
        pip.wand.cast()
        pip.run(3_000)

        pip.userLevel = 0f
        pip.run(600)

        assertTrue(!pip.wand.isOut)
    }

    @Test
    fun shouldKeepTappingItsChinWhileItWavesItsWand() {
        val thinking = inCall(LiveLook.LISTENING, isHermesWorking = true)
        val both = inCall(LiveLook.LISTENING, isHermesWorking = true)
        thinking.run(2_000)
        both.run(2_000)

        both.wand.cast()
        both.run(1_500)
        thinking.run(1_500)

        assertEquals(1f, both.wand.shown, 0f)
        assertEquals(thinking.outer.x to thinking.outer.y, both.outer.x to both.outer.y)
    }

    @Test
    fun shouldKeepOneHandOnItsEarWhileItWavesItsWandMuted() {
        val pip = muted(LiveLook.LISTENING)
        pip.run(2_000, rolling = false)

        pip.wand.cast()
        pip.run(1_500, rolling = false)

        assertEquals(1f, pip.wand.shown, 0f)
        assertTrue("outer hand at ${pip.outer.y}", pip.outer.y > 0f)
        assertTrue("inner hand at ${pip.inner.y}", pip.inner.y < -0.1f)
    }

    @Test
    fun shouldNotJumpBetweenItsLooks() {
        val looks = listOf<(PipMotion) -> Unit>(
            { it.edge = null },
            { it.live = BubbleLook(LiveLook.LISTENING, isHermesWorking = false) },
            { it.live = BubbleLook(LiveLook.RESTING, isHermesWorking = false, isMuted = true) },
            { it.live = BubbleLook(LiveLook.TALKING, isHermesWorking = false, isMuted = true) },
            { it.live = BubbleLook(LiveLook.LISTENING, isHermesWorking = true) },
            { it.edge = OrbEdge.LEFT },
            { it.live = null }
        )
        val pip = pip()
        pip.run(2_000)

        val steps = looks.flatMap { change ->
            change(pip)
            pip.record(1_500) { listOf(it.inner.x, it.inner.y, it.outer.x, it.outer.y, it.facing) }
        }.zipWithNext { before, after -> before.zip(after) { a, b -> abs(a - b) }.max() }

        // At most a sixth of the way from one edge to the other within a frame of 20 ms.
        assertTrue("jumped by ${steps.max()}", steps.max() < 0.12f)
    }

    @Test
    fun shouldFinishABlinkWhenItStopsMoving() {
        val pip = pip()
        while (pip.blink < 0.5f) pip.step(20)

        val lids = pip.record(1_000, rolling = false) { it.blink }

        assertTrue("eyes snapped open to ${lids.first()}", lids.first() > 0.2f)
        assertEquals(0f, lids.last(), 0f)
        assertNull(pip.frameRate)
    }

    @Test
    fun shouldBlinkNowAndThenAndNeverKeepItsEyesShut() {
        val pip = pip()
        val frames = pip.record(60_000) { it.blink }

        val blinks = frames.zipWithNext().count { (before, after) -> before == 0f && after > 0f }

        assertTrue("$blinks blinks a minute", blinks in 10..30)
        val shut = frames.runningFold(0) { run, lid -> if (lid > 0f) run + 1 else 0 }.max() * 20
        assertTrue("shut for $shut ms", shut < 200)
    }

    @Test
    fun shouldDrawFewFramesAtRestAndNoneWithoutIdleMotion() {
        val resting = pip()
        val still = pip()
        resting.run(100)

        val rates = resting.record(20_000) { it.frameRate }
        still.run(2_000, rolling = false)

        assertEquals(setOf(8, FRAME_RATE), rates.dropWhile { it == MOVING_FRAME_RATE }.toSet())
        assertTrue(rates.count { it == 8 } > rates.size * 2 / 3)
        assertNull(still.frameRate)
    }

    @Test
    fun shouldHoldTheHandUpWithoutWavingWhenIdleMotionIsOff() {
        val pip = pip().apply { mood = OrbMood.UNREAD }
        pip.run(1_500, rolling = false)
        val before = pip.inner.x
        pip.run(5_000, rolling = false)

        assertEquals(before, pip.inner.x, 0f)
        assertNull(pip.frameRate)
    }

    @Test
    fun shouldStartSmoothlyAfterARareFrame() {
        val pip = pip()
        pip.run(3_000, frameMs = 250)
        pip.mood = OrbMood.UNREAD

        pip.run(250, frameMs = 250)

        assertTrue("raised by ${pip.news}", pip.news < 0.3f)
    }

    @Test
    fun shouldLeanBackAndTrailItsHandsWhileItIsDragged() {
        val pip = pip()
        pip.run(2_000)
        val (hand, lean) = pip.outer.x to pip.lean
        repeat(10) { pip.step(20, OrbPlace(100f + 40 * it, 0f, 100f)) }

        assertTrue("hand moved by ${pip.outer.x - hand}", pip.outer.x < hand - 0.05f)
        assertTrue("leans by ${pip.lean - lean}", pip.lean > lean + 0.05f)
    }

    @Test
    fun shouldTurnToTheMiddleOfTheScreenAtBothEdgesAndToTheUserAwayFromThem() {
        val pip = pip()

        val facing = listOf(OrbEdge.LEFT, OrbEdge.RIGHT, null).map {
            pip.edge = it
            pip.run(2_000)
            pip.facing
        }

        assertEquals(listOf(-1f, 1f, 0f), facing)
    }

    @Test
    fun shouldShowTheWholeMoodAtOnceWithoutAnimation() {
        val pip = pip().apply { mood = OrbMood.UNREAD }

        pip.jumpToMood()

        assertEquals(0.56f, pip.inner.y, 0.001f)
    }

    @Test
    fun shouldLeaveNothingOfACallBehindWhenTheBubbleGoesAway() {
        val pip = inCall(LiveLook.LISTENING)
        pip.userLevel = 0.6f
        pip.run(1_000)
        pip.live = null

        pip.settleLive()

        assertEquals(listOf(0f, 0f), listOf(pip.light, pip.listening))
    }

    @Test
    fun shouldStayPreciseAfterDaysOfWorking() {
        val pip = pip().apply { mood = OrbMood.WORKING }
        repeat(3_000_000) { pip.step(100) }

        val steps = pip.record(5_000) { it.outer.y }.zipWithNext { a, b -> abs(a - b) }

        assertTrue("jumped by ${steps.max()}", steps.max() < 0.02f)
        assertTrue("moved by ${steps.sum()}", steps.sum() > 0.1f)
    }

    private fun pip() = PipMotion(Random(7)).apply {
        edge = OrbEdge.RIGHT
        jumpToMood()
    }

    private fun muted(look: LiveLook, isHermesWorking: Boolean = false) =
        pip().apply { live = BubbleLook(look, isHermesWorking, isMuted = true) }

    private fun inCall(look: LiveLook, isHermesWorking: Boolean = false) =
        pip().apply { live = BubbleLook(look, isHermesWorking) }

    /** Returns how far the mouth is open at the end of every loud and quiet part. */
    private fun PipMotion.speakSyllables(count: Int, loud: Float, quiet: Float) = List(count) {
        voiceLevel = loud
        run(120)
        val open = mouth.opening
        voiceLevel = quiet
        run(120)
        open to mouth.opening
    }

    private fun PipMotion.handTravel(durationMs: Long) =
        record(durationMs) { it.inner.x }.let { it.max() - it.min() }

    private fun <T> PipMotion.record(
        durationMs: Long,
        rolling: Boolean = true,
        value: (PipMotion) -> T
    ) = List((durationMs / 20).toInt()) {
        step(20, rolling = rolling)
        value(this)
    }

    private fun PipMotion.run(durationMs: Long, frameMs: Long = 20, rolling: Boolean = true) =
        repeat((durationMs / frameMs).toInt()) { step(frameMs, rolling = rolling) }

    private fun PipMotion.step(frameMs: Long, spot: OrbPlace? = null, rolling: Boolean = true) {
        val now = (clocks[this] ?: 1_000L) + frameMs
        clocks[this] = now
        advance(now, spot, rolling)
    }
}
