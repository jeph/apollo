package io.jeph.apollo.headset

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HeadsetSessionTest {
    private val link = FakeLink()
    private val clock = FakeClock()
    private val events = mutableListOf<HeadsetEvent>()
    private val session = HeadsetSession(link, clock::schedule, events::add)

    private fun open() {
        session.press()
        clock.advance(1_000)
        link.hasAudio = true
        clock.advance(50)
    }

    private fun closeMicrophone() {
        link.hasAudio = false
        session.audioChanged()
    }

    @Test
    fun shouldAnswerTheHeadsetAndAnnounceTheAssistantASecondLater() {
        session.press()
        clock.advance(999)
        val justBefore = link.calls.toList()
        clock.advance(1)

        assertEquals(listOf("answer"), justBefore)
        assertEquals(listOf("answer", "start"), link.calls)
        assertEquals(listOf(HeadsetEvent.PRESSED), events)
    }

    @Test
    fun shouldAnswerOnlyAfterTheSoundOfThePress() {
        session.press()
        clock.advance(399)
        val duringTheSound = link.calls.toList()
        clock.advance(1)

        assertEquals(emptyList<String>(), duringTheSound)
        assertEquals(listOf("answer"), link.calls)
    }

    @Test
    fun shouldStillAnswerWhenApolloEndsTheCallRightAfterThePress() {
        session.press()
        session.close()
        clock.advance(10_000)

        assertEquals(listOf("answer"), link.calls)
        assertFalse(session.isOn)
    }

    @Test
    fun shouldNotTakeTheAudioOfTheAnswerForTheCall() {
        session.press()
        clock.advance(400)
        link.hasAudio = true
        session.audioChanged()
        clock.advance(300)
        closeMicrophone()

        assertTrue(session.isOpening)
        assertEquals(listOf(HeadsetEvent.PRESSED), events)
    }

    @Test
    fun shouldWaitForTheAudioOfTheAnswerToEndOnASlowHeadset() {
        session.press()
        clock.advance(400)
        link.hasAudio = true
        clock.advance(1_000)
        val beforeItEnded = link.calls.toList()
        link.hasAudio = false
        clock.advance(50)

        assertEquals(listOf("answer"), beforeItEnded)
        assertEquals(listOf("answer", "start"), link.calls)
        assertTrue(session.isOn)
    }

    @Test
    fun shouldTryAgainWhenAndroidIsNotReadyForTheAssistantYet() {
        link.starts = false
        session.press()
        clock.advance(1_000)
        link.starts = true
        clock.advance(50)
        link.hasAudio = true
        clock.advance(50)

        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.OPENED), events)
    }

    @Test
    fun shouldSayWhenTheMicrophoneIsOpen() {
        session.press()
        clock.advance(1_000)
        val beforeAudio = session.isOpening
        link.hasAudio = true
        clock.advance(50)

        assertTrue(beforeAudio)
        assertFalse(session.isOpening)
        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.OPENED), events)
    }

    @Test
    fun shouldIgnoreAMessageAboutTheAnswerThatArrivesDuringTheCall() {
        open()
        session.audioChanged()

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

        assertEquals(listOf("answer", "start"), link.calls)
        assertEquals(
            listOf(HeadsetEvent.PRESSED, HeadsetEvent.OPENED, HeadsetEvent.RELEASED),
            events
        )
    }

    @Test
    fun shouldStillAnswerWhenThePhoneRingsRightAfterThePress() {
        session.press()
        session.phoneRang()
        clock.advance(10_000)

        assertEquals(listOf("answer"), link.calls)
        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.RELEASED), events)
    }

    @Test
    fun shouldStartNothingWhenPressedAgainBeforeTheMicrophoneIsOpen() {
        session.press()
        clock.advance(600)
        session.press()
        clock.advance(10_000)

        assertEquals(listOf("answer", "answer"), link.calls)
        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.RELEASED), events)
    }

    @Test
    fun shouldFailWhenTheMicrophoneNeverOpens() {
        session.press()
        clock.advance(5_000)

        assertEquals(listOf("answer", "start", "stop"), link.calls)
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

        assertEquals(listOf("answer", "start", "stop"), link.calls)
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
    override var hasAudio = false

    override fun answer() {
        calls += "answer"
    }

    override fun start(): Boolean {
        if (starts) calls += "start"
        return starts
    }

    override fun stop() {
        calls += "stop"
    }
}

private class FakeClock {
    private class Task(val due: Long, val action: () -> Unit)

    private val tasks = mutableListOf<Task>()
    private var now = 0L

    fun schedule(delayMs: Long, action: () -> Unit): () -> Unit {
        val task = Task(now + delayMs, action)
        tasks += task
        return { tasks -= task }
    }

    fun advance(ms: Long) {
        val end = now + ms
        while (true) {
            val next = tasks.filter { it.due <= end }.minByOrNull { it.due } ?: break
            tasks -= next
            now = next.due
            next.action()
        }
        now = end
    }
}
