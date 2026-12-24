package io.jeph.apollo.live

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LiveMicrophoneTest {
    private val answers = mutableListOf<Refusal?>()
    private val events = mutableListOf<LiveMicrophoneEvent>()
    private val service = FakeService()
    private val audio = FakeAudio()
    private val microphone = LiveMicrophone(service, audio, events::add)

    private fun hold() {
        microphone.start(answers::add)
        assertTrue(microphone.serviceStarted(null))
    }

    @Test
    fun shouldAnswerOnlyOnceTheServiceAndTheCallAudioAreOn() {
        microphone.start(answers::add)
        assertEquals(emptyList<Refusal?>(), answers)

        assertTrue(microphone.serviceStarted(null))

        assertEquals(listOf<Refusal?>(null), answers)
        assertTrue(audio.isOpen)
    }

    @Test
    fun shouldSayWhyTheServiceCouldNotStart() {
        service.refusal = Refusal.PERMISSION
        microphone.start(answers::add)

        assertEquals(listOf<Refusal?>(Refusal.PERMISSION), answers)
        assertFalse(microphone.serviceStarted(null))
    }

    @Test
    fun shouldEndTheServiceWhenAndroidKeepsItInTheBackground() {
        microphone.start(answers::add)

        assertFalse(microphone.serviceStarted(Refusal.BACKGROUND))

        assertEquals(listOf<Refusal?>(Refusal.BACKGROUND), answers)
        assertFalse(audio.isOpen)
    }

    @Test
    fun shouldRefuseDuringAPhoneCall() {
        audio.available = false
        microphone.start(answers::add)

        assertFalse(microphone.serviceStarted(null))

        assertEquals(listOf<Refusal?>(Refusal.CALL), answers)
    }

    @Test
    fun shouldEndAServiceThatArrivesAfterItWasStopped() {
        microphone.start(answers::add)
        microphone.stop()
        assertEquals(0, service.stops)

        assertFalse(microphone.serviceStarted(null))

        assertFalse(audio.isOpen)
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
        assertEquals(listOf(LiveMicrophoneEvent.HungUp), events)
    }

    @Test
    fun shouldReportAPhoneCallAndItsEnd() {
        hold()
        audio.report(Interruption.BRIEF)
        audio.report(Interruption.BRIEF)
        audio.report(null)

        assertEquals(
            listOf(
                LiveMicrophoneEvent.Interrupted(Interruption.BRIEF),
                LiveMicrophoneEvent.Resumed
            ),
            events
        )
    }

    @Test
    fun shouldTakeAudioBackFromAnotherAppWhenAsked() {
        hold()
        audio.report(Interruption.LASTING)
        audio.available = false
        microphone.resume()
        assertEquals(
            listOf<LiveMicrophoneEvent>(LiveMicrophoneEvent.Interrupted(Interruption.LASTING)),
            events
        )

        audio.available = true
        microphone.resume()

        assertEquals(LiveMicrophoneEvent.Resumed, events.last())
    }

    @Test
    fun shouldNotTakeAudioFromAPhoneCall() {
        hold()
        audio.report(Interruption.BRIEF)
        microphone.resume()

        assertEquals(
            listOf<LiveMicrophoneEvent>(LiveMicrophoneEvent.Interrupted(Interruption.BRIEF)),
            events
        )
    }

    @Test
    fun shouldForgetAnInterruptionWhenStartedAgain() {
        hold()
        audio.report(Interruption.LASTING)
        microphone.stop()
        hold()
        audio.report(Interruption.LASTING)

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
    lateinit var report: (Interruption?) -> Unit

    override fun open(onInterruption: (Interruption?) -> Unit): Boolean {
        report = onInterruption
        isOpen = available
        return available
    }

    override fun close() {
        isOpen = false
    }
}
