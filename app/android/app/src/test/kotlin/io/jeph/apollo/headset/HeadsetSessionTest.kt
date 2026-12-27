package io.jeph.apollo.headset

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HeadsetSessionTest {
    private val link = FakeLink()
    private val clock = FakeClock()
    private val events = mutableListOf<HeadsetEvent>()
    private val opened = mutableListOf<Boolean>()
    private val session = HeadsetSession(link, clock::schedule, events::add)

    private fun open() {
        session.press()
        clock.advance(1_000)
        session.audioChanged(HeadsetAudio.CONNECTED)
    }

    @Test
    fun shouldAnswerTheHeadsetAndAnnounceTheAssistantASecondLater() {
        session.press()
        val atOnce = link.calls.toList()
        clock.advance(999)
        val justBefore = link.calls.toList()
        clock.advance(1)

        assertEquals(listOf("answer"), atOnce)
        assertEquals(listOf("answer"), justBefore)
        assertEquals(listOf("answer", "start"), link.calls)
        assertEquals(listOf(HeadsetEvent.PRESSED), events)
    }

    @Test
    fun shouldNotTakeTheAudioOfTheAnswerForTheCall() {
        session.press()
        session.audioChanged(HeadsetAudio.CONNECTING)
        session.audioChanged(HeadsetAudio.CONNECTED)
        session.whenOpen(opened::add)
        session.audioChanged(HeadsetAudio.DISCONNECTED)

        assertEquals(emptyList<Boolean>(), opened)
        assertEquals(listOf(HeadsetEvent.PRESSED), events)
    }

    @Test
    fun shouldWaitForTheAudioOfTheAnswerToEndOnASlowHeadset() {
        session.press()
        session.audioChanged(HeadsetAudio.CONNECTING)
        clock.advance(1_000)
        session.audioChanged(HeadsetAudio.CONNECTED)
        val beforeItEnded = link.calls.toList()
        session.audioChanged(HeadsetAudio.DISCONNECTED)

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
        clock.advance(100)
        session.audioChanged(HeadsetAudio.CONNECTED)
        session.whenOpen(opened::add)

        assertEquals(listOf(true), opened)
    }

    @Test
    fun shouldLetTheCallStartOnceTheMicrophoneIsOpen() {
        session.press()
        session.whenOpen(opened::add)
        clock.advance(1_000)
        val beforeAudio = opened.toList()
        session.audioChanged(HeadsetAudio.CONNECTED)

        assertEquals(emptyList<Boolean>(), beforeAudio)
        assertEquals(listOf(true), opened)
    }

    @Test
    fun shouldNotLetACallStartThatWasHungUpWhileItWaited() {
        session.press()
        session.whenOpen(opened::add)
        session.stopWaiting()
        clock.advance(1_000)
        session.audioChanged(HeadsetAudio.CONNECTED)

        assertEquals(listOf(false), opened)
    }

    @Test
    fun shouldEndWhenTheAudioDisconnects() {
        open()
        session.audioChanged(HeadsetAudio.DISCONNECTED)

        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.RELEASED), events)
        assertFalse(session.isOn)
    }

    @Test
    fun shouldStartNothingWhenPressedAgainBeforeTheMicrophoneIsOpen() {
        session.press()
        session.whenOpen(opened::add)
        clock.advance(600)
        session.press()
        clock.advance(10_000)

        assertEquals(listOf("answer", "answer"), link.calls)
        assertEquals(listOf(false), opened)
        assertEquals(listOf(HeadsetEvent.PRESSED, HeadsetEvent.RELEASED), events)
    }

    @Test
    fun shouldFailWhenTheMicrophoneNeverOpens() {
        session.press()
        session.whenOpen(opened::add)
        clock.advance(5_000)

        assertEquals(listOf("answer", "start", "stop"), link.calls)
        assertEquals(listOf(false), opened)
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
        session.audioChanged(HeadsetAudio.DISCONNECTED)
        session.close()

        assertEquals(listOf("answer", "start", "stop"), link.calls)
        assertEquals(listOf(HeadsetEvent.PRESSED), events)
    }

    @Test
    fun shouldStartAgainAfterACall() {
        open()
        session.audioChanged(HeadsetAudio.DISCONNECTED)
        open()
        session.whenOpen(opened::add)

        assertEquals(listOf(true), opened)
    }
}

private class FakeLink : HeadsetLink {
    val calls = mutableListOf<String>()
    var starts = true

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
