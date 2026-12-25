package io.jeph.apollo.live.screen

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ScreenShareTest {
    private val prompt = FakePrompt()
    private val service = FakeService()
    private val capture = FakeCapture()
    private val events = mutableListOf<ScreenEvent>()
    private val answers = mutableListOf<ScreenRefusal?>()
    private val share = ScreenShare(prompt, service, capture, events::add)

    private class FakePrompt : ScreenPrompt<String> {
        var answer: ((String?) -> Unit)? = null

        override fun ask(onAnswer: (String?) -> Unit) {
            answer = onAnswer
        }

        override fun cancel() {
            answer = null
        }
    }

    private class FakeService : SharingService {
        var refusal: ScreenRefusal? = null
        var isStarted = false

        override fun start(): ScreenRefusal? {
            isStarted = refusal == null
            return refusal
        }

        override fun stop() {
            isStarted = false
        }
    }

    private class FakeCapture : ScreenCapture<String> {
        var grant: String? = null
        var works = true
        lateinit var emit: (ScreenEvent) -> Unit

        override fun open(grant: String, onEvent: (ScreenEvent) -> Unit): Boolean {
            emit = onEvent
            if (works) this.grant = grant
            return works
        }

        override fun look(onLook: (ScreenLook?) -> Unit) =
            onLook(ScreenLook.Unseen(ScreenObstacle.BLOCKED))

        override fun close() {
            grant = null
        }
    }

    private fun shareScreen() {
        share.start(answers::add)
        prompt.answer?.invoke("whole screen")
        assertTrue(share.serviceStarted(null))
    }

    @Test
    fun shouldCaptureWhatTheUserChose() {
        shareScreen()

        assertEquals(listOf<ScreenRefusal?>(null), answers)
        assertEquals("whole screen", capture.grant)
    }

    @Test
    fun shouldSayThatTheUserDeclined() {
        share.start(answers::add)
        prompt.answer?.invoke(null)

        assertEquals(listOf(ScreenRefusal.DECLINED), answers)
        assertFalse(service.isStarted)
    }

    @Test
    fun shouldSayThatAndroidRefusedTheService() {
        service.refusal = ScreenRefusal.UNAVAILABLE
        share.start(answers::add)
        prompt.answer?.invoke("whole screen")

        assertEquals(listOf(ScreenRefusal.UNAVAILABLE), answers)
    }

    @Test
    fun shouldEndTheServiceWhenAndroidGivesNoCapture() {
        capture.works = false
        share.start(answers::add)
        prompt.answer?.invoke("whole screen")

        assertFalse(share.serviceStarted(null))
        assertEquals(listOf(ScreenRefusal.UNAVAILABLE), answers)
    }

    @Test
    fun shouldTakeTheQuestionAwayWhenTheCallEndsBeforeTheAnswer() {
        share.start(answers::add)

        share.stop()

        assertNull(prompt.answer)
    }

    @Test
    fun shouldLetTheServiceEndItselfWhenTheCallEndsWhileItStarts() {
        share.start(answers::add)
        prompt.answer?.invoke("whole screen")

        share.stop()

        assertTrue(service.isStarted)
        assertFalse(share.serviceStarted(null))
        assertNull(capture.grant)
    }

    @Test
    fun shouldLeaveNoCaptureBehindWhenAndroidEndsIt() {
        shareScreen()

        capture.emit(ScreenEvent.Ended(ScreenEnd.LOCKED))
        share.end(ScreenEnd.STOPPED)

        assertEquals(listOf(ScreenEvent.Ended(ScreenEnd.LOCKED)), events)
        assertNull(capture.grant)
        assertFalse(service.isStarted)
    }

    @Test
    fun shouldAnswerNoLookOnceItIsOver() {
        val looks = mutableListOf<ScreenLook?>()
        shareScreen()
        share.stop()

        share.look(looks::add)

        assertEquals(listOf<ScreenLook?>(null), looks)
    }
}
