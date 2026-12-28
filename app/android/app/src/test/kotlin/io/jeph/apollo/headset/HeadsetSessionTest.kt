package io.jeph.apollo.headset

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HeadsetSessionTest {
    private val link = FakeLink()
    private val clock = FakeClock()
    private val events = mutableListOf<HeadsetEvent>()
    private val session = HeadsetSession(link, clock::now, clock::schedule, events::add)

    private fun open() {
        session.press()
        link.hasAudio = true
        clock.advance(50)
    }

    private fun closeMicrophone() {
        link.hasAudio = false
        session.audioChanged(hasOpened = false)
    }

    @Test
    fun shouldOpenTheMicrophoneRightAfterThePress() {
        session.press()

        assertEquals(listOf("start"), link.calls)
        assertEquals(listOf(HeadsetEvent.PRESSED), events)
    }

    @Test
    fun shouldKeepTheMicrophoneThatOpensInTime() {
        session.press()
        clock.advance(750)
        val beforeAudio = session.isOpening
        link.hasAudio = true
        clock.advance(50)

        assertTrue(beforeAudio)
        assertFalse(session.isOpening)
        assertEquals(listOf("start"), link.calls)
        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.OPENED), events)
    }

    @Test
    fun shouldOpenTheMicrophoneAgainWhenItOpensTooLateForTheButtonToHangUp() {
        session.press()
        clock.advance(800)
        link.hasAudio = true
        clock.advance(300)
        val beforeItClosed = link.calls.toList()
        link.hasAudio = false
        clock.advance(50)
        val beforeItOpenedAgain = events.toList()
        link.hasAudio = true
        clock.advance(50)

        assertEquals(listOf("start", "stop"), beforeItClosed)
        assertEquals(listOf(HeadsetEvent.PRESSED), beforeItOpenedAgain)
        assertEquals(listOf("start", "stop", "start"), link.calls)
        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.OPENED), events)
    }

    @Test
    fun shouldNotTakeLateMessagesAboutTheFirstMicrophoneForTheEnd() {
        session.press()
        clock.advance(800)
        link.hasAudio = true
        clock.advance(50)
        link.hasAudio = false
        session.audioChanged(hasOpened = true)
        clock.advance(50)
        session.audioChanged(hasOpened = true)
        session.audioChanged(hasOpened = false)

        assertTrue(session.isOpening)
        assertEquals(listOf(HeadsetEvent.PRESSED), events)
    }

    @Test
    fun shouldTryAgainWhenAndroidIsNotReadyYet() {
        link.starts = false
        session.press()
        clock.advance(200)
        link.starts = true
        clock.advance(50)
        link.hasAudio = true
        clock.advance(50)

        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.OPENED), events)
    }

    @Test
    fun shouldStillAnswerWhenApolloEndsTheCallBeforeAndroidIsReady() {
        link.starts = false
        session.press()
        session.close()
        clock.advance(10_000)

        assertEquals(listOf("answer"), link.calls)
        assertFalse(session.isOn)
    }

    @Test
    fun shouldIgnoreAMessageAboutTheCallBeforeThatArrivesLate() {
        session.press()
        session.audioChanged(hasOpened = false)
        link.hasAudio = true
        clock.advance(50)
        session.audioChanged(hasOpened = false)

        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.OPENED), events)
        assertTrue(session.isOn)
    }

    @Test
    fun shouldEndWhenTheAudioDisconnects() {
        open()
        closeMicrophone()

        assertEquals(
            listOf(HeadsetEvent.PRESSED, HeadsetEvent.OPENED, HeadsetEvent.RELEASED),
            events
        )
        assertFalse(session.isOn)
    }

    @Test
    fun shouldEndAsSoonAsThePhoneRingsAlthoughItsAudioIsOn() {
        open()
        session.phoneRang()
        session.phoneRang()

        assertEquals(listOf("start"), link.calls)
        assertEquals(
            listOf(HeadsetEvent.PRESSED, HeadsetEvent.OPENED, HeadsetEvent.RELEASED),
            events
        )
    }

    @Test
    fun shouldStillAnswerWhenThePhoneRingsBeforeAndroidIsReady() {
        link.starts = false
        session.press()
        session.phoneRang()
        clock.advance(10_000)

        assertEquals(listOf("answer"), link.calls)
        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.RELEASED), events)
    }

    @Test
    fun shouldEndWhenPressedAgainWhileTheMicrophoneOpens() {
        session.press()
        clock.advance(300)
        session.audioChanged(hasOpened = true)
        clock.advance(10_000)

        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.RELEASED), events)
    }

    @Test
    fun shouldEndWhenPressedAgainBeforeTheMicrophoneOpensLate() {
        session.press()
        clock.advance(1_000)
        link.stops = false
        link.hasAudio = true
        clock.advance(10_000)

        assertEquals(listOf("start", "stop"), link.calls)
        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.RELEASED), events)
    }

    @Test
    fun shouldStartNothingWhenPressedAgainWhileTheMicrophoneIsClosedInBetween() {
        session.press()
        clock.advance(800)
        link.hasAudio = true
        clock.advance(50)
        session.press()
        link.hasAudio = false
        clock.advance(10_000)

        assertEquals(listOf("start", "stop", "answer"), link.calls)
        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.RELEASED), events)
    }

    @Test
    fun shouldFailWhenTheMicrophoneNeverOpens() {
        session.press()
        clock.advance(5_000)

        assertEquals(listOf("start", "stop"), link.calls)
        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.FAILED), events)
    }

    @Test
    fun shouldStayOpenPastTheTimeToOpen() {
        open()
        clock.advance(60_000)

        assertTrue(session.isOn)
    }

    @Test
    fun shouldCloseTheAudioOnceWhenApolloEndsTheCall() {
        open()
        session.close()
        closeMicrophone()
        session.close()

        assertEquals(listOf("start", "stop"), link.calls)
        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.OPENED), events)
    }

    @Test
    fun shouldStartAgainAfterACall() {
        open()
        closeMicrophone()
        events.clear()
        open()

        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.OPENED), events)
    }
}

private class FakeLink : HeadsetLink {
    val calls = mutableListOf<String>()
    var starts = true
    var stops = true
    override var hasAudio = false

    override fun answer() {
        calls += "answer"
    }

    override fun start(): Boolean {
        if (starts) calls += "start"
        return starts
    }

    override fun stop(): Boolean {
        calls += "stop"
        return stops
    }
}

private class FakeClock {
    private class Task(val due: Long, val action: () -> Unit)

    private val tasks = mutableListOf<Task>()
    private var time = 0L

    fun now() = time

    fun schedule(delayMs: Long, action: () -> Unit): () -> Unit {
        val task = Task(time + delayMs, action)
        tasks += task
        return { tasks -= task }
    }

    fun advance(ms: Long) {
        val end = time + ms
        while (true) {
            val next = tasks.filter { it.due <= end }.minByOrNull { it.due } ?: break
            tasks -= next
            time = next.due
            next.action()
        }
        time = end
    }
}
