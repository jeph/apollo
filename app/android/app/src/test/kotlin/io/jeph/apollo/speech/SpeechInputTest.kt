package io.jeph.apollo.speech

import org.junit.Assert.assertEquals
import org.junit.Test

class SpeechInputTest {
    private val events = mutableListOf<SpeechEvent>()
    private val levels = mutableListOf<Float>()
    private val timers = mutableListOf<() -> Unit>()
    private val recognizer = FakeRecognizer()
    private var interruptions = 0
    private val input = SpeechInput(
        recognizer,
        { _, action -> timers += action },
        levels::add,
        { interruptions++ }
    ) { events += it }
    private val reports get() = recognizer.listener

    @Test
    fun shouldReportEachChangeAndThenTheFinalText() {
        input.listen(1)
        reports.ready()
        reports.partial("turn")
        reports.partial("turn")
        reports.partial("turn on")
        reports.result("Turn on the lights")

        assertEquals(
            listOf(
                SpeechEvent.Partial(1, "turn"),
                SpeechEvent.Partial(1, "turn on"),
                SpeechEvent.Heard(1, "Turn on the lights")
            ),
            events
        )
    }

    @Test
    fun shouldKeepEarlierWordsWhenSpeechContinuesAfterAPause() {
        input.listen(1)
        reports.ready()
        reports.partial("water the plants")
        reports.segment("Water the plants")
        reports.partial("and call")
        reports.segment(" and call Anna")
        reports.result(null)

        assertEquals(
            listOf(
                SpeechEvent.Partial(1, "water the plants"),
                SpeechEvent.Partial(1, "Water the plants"),
                SpeechEvent.Partial(1, "Water the plants and call"),
                SpeechEvent.Partial(1, "Water the plants and call Anna"),
                SpeechEvent.Heard(1, "Water the plants and call Anna")
            ),
            events
        )
    }

    @Test
    fun shouldSendWhatWasHeardOnceNoNewWordsArrive() {
        input.listen(1)
        reports.ready()
        reports.partial("water")
        reports.partial("water the plants")
        val (afterFirstWords, afterLastWords) = timers.toList()

        afterFirstWords()
        assertEquals(listOf("start"), recognizer.calls)

        afterLastWords()
        assertEquals(SpeechEvent.Heard(1, "water the plants"), events.last())
        assertEquals(listOf("start", "cancel"), recognizer.calls)
    }

    @Test
    fun shouldNotSendAfterAPauseOnceStopped() {
        input.listen(1)
        reports.ready()
        reports.partial("water the plants")
        input.stop()
        timers.first()()

        assertEquals(listOf(SpeechEvent.Partial(1, "water the plants")), events)
    }

    @Test
    fun shouldSendTheLastPartialWhenTheFinalResultIsMissing() {
        input.listen(1)
        reports.ready()
        reports.partial("turn on the lights")
        reports.result(null)

        assertEquals(
            listOf(
                SpeechEvent.Partial(1, "turn on the lights"),
                SpeechEvent.Heard(1, "turn on the lights")
            ),
            events
        )
    }

    @Test
    fun shouldSendTheLastPartialWhenTheRecognizerFindsNoMatchForIt() {
        input.listen(1)
        reports.ready()
        reports.partial("Apollo")
        reports.failure(ListenFailure.SILENCE)

        assertEquals(
            listOf(SpeechEvent.Partial(1, "Apollo"), SpeechEvent.Heard(1, "Apollo")),
            events
        )
    }

    @Test
    fun shouldReportSilenceWhenNothingWasHeard() {
        input.listen(1)
        reports.ready()
        reports.result(null)

        assertEquals(listOf(SpeechEvent.ListenFailed(1, ListenFailure.SILENCE)), events)
    }

    @Test
    fun shouldReportWhyListeningFailed() {
        input.listen(1)
        reports.failure(ListenFailure.PERMISSION)

        assertEquals(listOf(SpeechEvent.ListenFailed(1, ListenFailure.PERMISSION)), events)
    }

    @Test
    fun shouldSendWordsStillBeingRecognizedWhenFinishedEarly() {
        input.listen(1)
        reports.ready()
        reports.partial("weather in")
        input.finish()
        reports.result("weather in Paris")

        assertEquals(
            listOf(
                SpeechEvent.Partial(1, "weather in"),
                SpeechEvent.Heard(1, "weather in Paris")
            ),
            events
        )
    }

    @Test
    fun shouldSendWhatWasHeardWhenTheRecognizerFailsWhileFinishing() {
        input.listen(1)
        reports.ready()
        reports.partial("weather")
        input.finish()
        reports.failure(ListenFailure.FAILED)

        assertEquals(
            listOf(SpeechEvent.Partial(1, "weather"), SpeechEvent.Heard(1, "weather")),
            events
        )
    }

    @Test
    fun shouldStaySilentAfterBeingStopped() {
        input.listen(1)
        input.stop()
        reports.partial("late words")
        reports.result("late words")

        assertEquals(emptyList<SpeechEvent>(), events)
    }

    @Test
    fun shouldNotGiveWordsFromAReplacedRequestToTheNextOne() {
        input.listen(1)
        input.listen(2)
        reports.partial("old words")
        reports.failure(ListenFailure.FAILED)
        reports.partial("more old words")
        reports.ready()
        reports.partial("new words")
        reports.result("new words")

        assertEquals(
            listOf(SpeechEvent.Partial(2, "new words"), SpeechEvent.Heard(2, "new words")),
            events
        )
    }

    @Test
    fun shouldStartOnlyTheNewestRequestOnceTheCancelledOneHasEnded() {
        input.listen(1)
        input.listen(2)
        input.listen(3)
        reports.result(null)

        assertEquals(listOf("start", "cancel", "start"), recognizer.calls)
    }

    @Test
    fun shouldStartTheNextRequestWhenACancelledRecognizerNeverReportsItsEnd() {
        input.listen(1)
        input.listen(2)
        timers.single()()
        reports.ready()
        reports.result("hello")

        assertEquals(listOf(SpeechEvent.Heard(2, "hello")), events)
    }

    @Test
    fun shouldNotLetAnOldTimerEndALaterCancellation() {
        input.listen(1)
        input.listen(2)
        reports.result(null)
        input.listen(3)
        timers.first()()

        assertEquals(listOf("start", "cancel", "start", "cancel"), recognizer.calls)
    }

    @Test
    fun shouldReportSilenceWhenFinishedBeforeListeningBegan() {
        input.listen(1)
        input.listen(2)
        input.finish()
        reports.result(null)

        assertEquals(listOf(SpeechEvent.ListenFailed(2, ListenFailure.SILENCE)), events)
    }

    @Test
    fun shouldQuietenTheOrbWhenListeningEnds() {
        input.listen(1)
        reports.ready()
        reports.level(0.7f)
        input.stop()
        reports.level(0.9f)

        assertEquals(listOf(0.7f, 0f), levels)
    }

    @Test
    fun shouldCancelEchoOnlyWhileListeningOverAReply() {
        input.listen(1, riverReply())
        input.listen(2)
        reports.result(null)

        assertEquals(listOf("start without echo", "cancel", "start"), recognizer.calls)
    }

    @Test
    fun shouldStaySilentWhileOnlyTheReplyIsHeard() {
        input.listen(1, riverReply())
        reports.ready()
        reports.level(0.7f)
        reports.partial("the river is")
        reports.segment("The river is wide")
        timers.forEach { it() }

        assertEquals(emptyList<SpeechEvent>(), events)
        assertEquals(emptyList<Float>(), levels)
        assertEquals(0, interruptions)
        assertEquals(listOf("start without echo"), recognizer.calls)
    }

    @Test
    fun shouldInterruptOnceAndKeepListeningToTheWholeSentence() {
        input.listen(1, riverReply())
        reports.ready()
        reports.partial("and how")
        reports.segment("And how")
        reports.partial("deep is it")
        reports.partial("deep is it today")
        reports.level(0.7f)
        timers.last()()

        assertEquals(1, interruptions)
        assertEquals(
            listOf(
                SpeechEvent.Partial(1, "And how deep is it"),
                SpeechEvent.Partial(1, "And how deep is it today"),
                SpeechEvent.Heard(1, "And how deep is it today")
            ),
            events
        )
        assertEquals(listOf(0.7f, 0f), levels)
    }

    @Test
    fun shouldForgetStrayWordsAfterAPause() {
        input.listen(1, riverReply())
        reports.ready()
        reports.segment("hm okay")
        timers.last()()
        reports.partial("so")
        assertEquals(0, interruptions)

        reports.partial("so how deep")
        assertEquals(listOf(SpeechEvent.Partial(1, "so how deep")), events)
    }

    @Test
    fun shouldIgnoreAnEchoThatTheRecognizerCorrectsAfterAPause() {
        val text = "Yes, but only in snapshots. I can take one picture of what's on your phone " +
            "screen at a time, not watch it live. I haven't looked at anything yet."
        val reply = SpokenReply(text)
        input.listen(1, reply)
        reports.ready()
        reply.progress(text.indexOf(" at a time"))
        reports.partial("Yes but only in snapshots I can take one picture of what's on your phone")
        timers.last()()

        reply.progress(text.length)
        reports.partial(
            "Yes but only in snapshots I can take one picture of what's on your phone screen anytime"
        )
        reports.segment(
            "Yes but only in snapshots I can take one picture of what's on your phone screen anytime"
        )

        assertEquals(0, interruptions)
        assertEquals(emptyList<SpeechEvent>(), events)
    }

    @Test
    fun shouldHearTheUserAfterAnEchoAndAPause() {
        input.listen(1, riverReply())
        reports.ready()
        reports.partial("the river is wide")
        timers.last()()

        reports.partial("the river is wide and how deep is that thing really")

        assertEquals(1, interruptions)
    }

    @Test
    fun shouldStopTheReplyWithoutSendingStop() {
        input.listen(1, riverReply())
        reports.ready()
        reports.partial("Stop")
        timers.last()()

        assertEquals(1, interruptions)
        assertEquals(
            listOf(
                SpeechEvent.Partial(1, "Stop"),
                SpeechEvent.ListenFailed(1, ListenFailure.SILENCE)
            ),
            events
        )
    }

    @Test
    fun shouldSendStopWhenNoReplyIsBeingRead() {
        input.listen(1)
        reports.ready()
        reports.result("Stop")

        assertEquals(listOf(SpeechEvent.Heard(1, "Stop")), events)
    }

    @Test
    fun shouldNotSendAnEchoWhenListeningEndsDuringTheReply() {
        input.listen(1, riverReply())
        reports.ready()
        reports.partial("the river is wide")
        reports.result(null)

        assertEquals(listOf(SpeechEvent.ListenFailed(1, ListenFailure.SILENCE)), events)
        assertEquals(0, interruptions)
    }
}

private fun riverReply() =
    SpokenReply("The river is wide and it flows to the sea").apply { progress(17) }

private class FakeRecognizer : Recognizer {
    val calls = mutableListOf<String>()
    lateinit var listener: Recognizer.Listener

    override fun start(listener: Recognizer.Listener, cancelEcho: Boolean) {
        this.listener = listener
        calls += if (cancelEcho) "start without echo" else "start"
    }

    override fun finish() {
        calls += "finish"
    }

    override fun cancel() {
        calls += "cancel"
    }

    override fun close() {
        calls += "close"
    }
}
