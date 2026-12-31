package io.jeph.apollo.live

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LiveMicrophoneTest {
    private val answers = mutableListOf<Refusal?>()
    private val events = mutableListOf<LiveMicrophoneEvent>()
    private val service = FakeService()
    private val audio = FakeAudio()
    private var now = 60_000L
    private val microphone = LiveMicrophone(service, audio, { now }, events::add)

    private fun hold(listensThroughout: Boolean = false) {
        microphone.start(listensThroughout, answers::add)
        assertTrue(microphone.serviceStarted(null))
    }

    @Test
    fun shouldAnswerOnlyOnceTheServiceAndTheCallAudioAreOn() {
        microphone.start(listensThroughout = false, answers::add)
        assertEquals(emptyList<Refusal?>(), answers)

        assertTrue(microphone.serviceStarted(null))

        assertEquals(listOf<Refusal?>(null), answers)
        assertTrue(audio.isOpen)
    }

    @Test
    fun shouldSayWhyTheServiceCouldNotStart() {
        service.refusal = Refusal.PERMISSION
        microphone.start(listensThroughout = false, answers::add)

        assertEquals(listOf<Refusal?>(Refusal.PERMISSION), answers)
        assertFalse(microphone.serviceStarted(null))
    }

    @Test
    fun shouldEndTheServiceWhenAndroidKeepsItInTheBackground() {
        microphone.start(listensThroughout = false, answers::add)

        assertFalse(microphone.serviceStarted(Refusal.UNAVAILABLE))

        assertEquals(listOf<Refusal?>(Refusal.UNAVAILABLE), answers)
        assertFalse(audio.isOpen)
    }

    @Test
    fun shouldRefuseDuringAPhoneCall() {
        audio.available = false
        microphone.start(listensThroughout = false, answers::add)

        assertFalse(microphone.serviceStarted(null))

        assertEquals(listOf<Refusal?>(Refusal.CALL), answers)
    }

    @Test
    fun shouldEndAServiceThatArrivesAfterItWasStopped() {
        microphone.start(listensThroughout = false, answers::add)
        microphone.stop()
        assertEquals(0, service.stops)

        assertFalse(microphone.serviceStarted(null))

        assertFalse(audio.isOpen)
    }

    @Test
    fun shouldEnterTheCallAgainOnceTheHeadsetsMicrophoneIsOpen() {
        hold()
        microphone.opened()

        assertEquals(1, audio.resumes)
        assertEquals(listOf(LiveMicrophoneEvent.OPENED), events)
    }

    @Test
    fun shouldLeaveTheSoundToAnotherAppWhenTheHeadsetsMicrophoneOpens() {
        hold()
        audio.report(Interruption.OTHER_SOUND)
        microphone.opened()

        assertEquals(Interruption.OTHER_SOUND, audio.pausedFor)
        assertEquals(
            listOf(LiveMicrophoneEvent.INTERRUPTED, LiveMicrophoneEvent.OPENED),
            events
        )
    }

    @Test
    fun shouldGiveEverythingBackWhenTheHeadsetsMicrophoneDoesNotOpen() {
        hold()
        microphone.fail()

        assertFalse(audio.isOpen)
        assertEquals(1, service.stops)
        assertEquals(listOf(LiveMicrophoneEvent.FAILED), events)
    }

    @Test
    fun shouldSayNothingAboutAHeadsetWithoutACall() {
        microphone.opened()
        microphone.fail()

        assertEquals(emptyList<LiveMicrophoneEvent>(), events)
    }

    @Test
    fun shouldGiveAudioBackWhenStopped() {
        hold()
        microphone.stop()

        assertFalse(audio.isOpen)
        assertEquals(1, service.stops)
        assertEquals(emptyList<LiveMicrophoneEvent>(), events)
    }

    @Test
    fun shouldGiveAudioBackAndReportOnceWhenHungUp() {
        hold()
        microphone.hangUp()
        microphone.hangUp()

        assertFalse(audio.isOpen)
        assertEquals(listOf(LiveMicrophoneEvent.HUNG_UP), events)
    }

    @Test
    fun shouldReportAPhoneCallAndItsEnd() {
        hold()
        audio.report(Interruption.OTHER_SOUND)
        audio.report(Interruption.PHONE_CALL)
        assertEquals(Interruption.PHONE_CALL, audio.pausedFor)
        audio.report(null)

        assertNull(audio.pausedFor)
        assertEquals(
            listOf(LiveMicrophoneEvent.INTERRUPTED, LiveMicrophoneEvent.RESUMED),
            events
        )
    }

    @Test
    fun shouldTakeAudioBackFromAnotherAppWhenAsked() {
        hold()
        audio.report(Interruption.OTHER_SOUND)
        microphone.resume()

        assertEquals(
            listOf(LiveMicrophoneEvent.INTERRUPTED, LiveMicrophoneEvent.RESUMED),
            events
        )
        assertNull(audio.pausedFor)
    }

    @Test
    fun shouldStayPausedWhenAndroidKeepsAudioFromIt() {
        hold()
        audio.report(Interruption.OTHER_SOUND)
        audio.available = false

        microphone.resume()

        assertEquals(listOf(LiveMicrophoneEvent.INTERRUPTED), events)
    }

    @Test
    fun shouldGoOnWhenTheOtherAppTakesAudioRightBack() {
        hold()
        audio.report(Interruption.OTHER_SOUND)
        microphone.resume()
        now += 300

        audio.report(Interruption.OTHER_SOUND)

        assertEquals(LiveMicrophoneEvent.RESUMED, events.last())
        assertNull(audio.pausedFor)
    }

    @Test
    fun shouldPauseAgainForAnotherAppLater() {
        hold()
        audio.report(Interruption.OTHER_SOUND)
        microphone.resume()
        now += 10_000

        audio.report(Interruption.OTHER_SOUND)

        assertEquals(LiveMicrophoneEvent.INTERRUPTED, events.last())
        assertEquals(Interruption.OTHER_SOUND, audio.pausedFor)
    }

    @Test
    fun shouldPauseForAPhoneCallRightAfterItWasResumed() {
        hold()
        audio.report(Interruption.OTHER_SOUND)
        microphone.resume()
        now += 300

        audio.report(Interruption.PHONE_CALL)

        assertEquals(LiveMicrophoneEvent.INTERRUPTED, events.last())
    }

    @Test
    fun shouldGoOnAfterAPhoneCallWhenItTalkedOverAnotherAppBefore() {
        hold()
        audio.report(Interruption.OTHER_SOUND)
        microphone.resume()
        audio.report(Interruption.OTHER_SOUND)
        now += 60_000
        audio.report(Interruption.PHONE_CALL)

        audio.report(Interruption.OTHER_SOUND)

        assertEquals(LiveMicrophoneEvent.RESUMED, events.last())
        assertNull(audio.pausedFor)
    }

    @Test
    fun shouldGoOnAfterAShortPhoneCallRightAfterItWasResumed() {
        hold()
        audio.report(Interruption.OTHER_SOUND)
        microphone.resume()
        audio.report(Interruption.PHONE_CALL)

        audio.report(Interruption.OTHER_SOUND)

        assertEquals(LiveMicrophoneEvent.RESUMED, events.last())
    }

    @Test
    fun shouldNotTakeAudioFromAPhoneCall() {
        hold()
        audio.report(Interruption.PHONE_CALL)
        microphone.resume()

        assertEquals(listOf(LiveMicrophoneEvent.INTERRUPTED), events)
    }

    @Test
    fun shouldKeepListeningWhileAnotherAppPlaysSoundIfAsked() {
        hold(listensThroughout = true)
        audio.report(Interruption.OTHER_SOUND)
        now += 60_000
        audio.report(null)
        audio.report(Interruption.OTHER_SOUND)

        assertNull(audio.pausedFor)
        assertEquals(emptyList<LiveMicrophoneEvent>(), events)
    }

    @Test
    fun shouldLeaveOnlyTheSoundToAPhoneCallWhenItListensThroughout() {
        hold(listensThroughout = true)
        audio.report(Interruption.PHONE_CALL)
        val duringTheCall = audio.pausedFor
        audio.report(Interruption.OTHER_SOUND)

        assertEquals(Interruption.PHONE_CALL, duringTheCall)
        assertNull(audio.pausedFor)
        assertEquals(emptyList<LiveMicrophoneEvent>(), events)
    }

    @Test
    fun shouldPauseTheNextCallThatDoesNotListenThroughout() {
        hold(listensThroughout = true)
        microphone.stop()
        hold()
        audio.report(Interruption.OTHER_SOUND)

        assertEquals(listOf(LiveMicrophoneEvent.INTERRUPTED), events)
    }

    @Test
    fun shouldForgetAnInterruptionWhenStartedAgain() {
        hold()
        audio.report(Interruption.OTHER_SOUND)
        microphone.stop()
        hold()
        audio.report(Interruption.OTHER_SOUND)

        assertEquals(2, events.size)
    }
}

private class FakeService : MicrophoneService {
    var refusal: Refusal? = null
    var stops = 0

    override fun start() = refusal

    override fun stop() {
        stops++
    }
}

private class FakeAudio : CallAudio {
    var available = true
    var isOpen = false
    var pausedFor: Interruption? = null
    var resumes = 0
    lateinit var report: (Interruption?) -> Unit

    override fun open(onInterruption: (Interruption?) -> Unit): Boolean {
        report = onInterruption
        isOpen = available
        if (available) pausedFor = null
        return available
    }

    override fun pause(interruption: Interruption) {
        pausedFor = interruption
    }

    override fun resume() {
        resumes++
        pausedFor = null
    }

    override fun close() {
        isOpen = false
    }
}
