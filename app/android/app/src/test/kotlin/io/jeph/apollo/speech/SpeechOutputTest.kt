package io.jeph.apollo.speech

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SpeechOutputTest {
    private val events = mutableListOf<SpeechEvent>()
    private val engine = FakeSpeechEngine()

    @Test
    fun shouldSplitLongTextBetweenSentences() {
        output(maxLength = 20).speak(1, "It rains. Take a coat. Then go.")

        assertEquals(listOf("It rains. ", "Take a coat. ", "Then go."), engine.texts)
    }

    @Test
    fun shouldSplitASentenceThatIsTooLongBetweenWords() {
        output(maxLength = 10).speak(1, "one two three four")

        assertEquals(listOf("one two ", "three four"), engine.texts)
    }

    @Test
    fun shouldNotSplitAnEmojiWhenAWordIsTooLong() {
        output(maxLength = 3).speak(1, "🚆🚆🚆")

        assertEquals(listOf("🚆", "🚆", "🚆"), engine.texts)
    }

    @Test
    fun shouldReportProgressRelativeToTheWholeText() {
        val output = output(maxLength = 12)
        output.speak(1, "It rains. Take a coat.")
        val (first, second) = engine.keys

        engine.listener.progress(first, 3, 8)
        engine.listener.done(first)
        engine.listener.progress(second, 0, 4)
        engine.listener.done(second)

        assertEquals(
            listOf(
                SpeechEvent.Progress(1, 3, 8),
                SpeechEvent.Progress(1, 10, 14),
                SpeechEvent.Spoken(1)
            ),
            events
        )
    }

    @Test
    fun shouldWidenProgressThatCutsAnEmojiInHalf() {
        output().speak(1, "Hi 🚆🚆!")

        engine.listener.progress(engine.keys.single(), 4, 6)

        assertEquals(listOf(SpeechEvent.Progress(1, 3, 7)), events)
    }

    @Test
    fun shouldIgnoreCallbacksFromReplacedSpeech() {
        val output = output()
        output.speak(1, "First")
        val replaced = engine.keys.single()
        output.speak(2, "Second")

        engine.listener.progress(replaced, 0, 5)
        engine.listener.failed(replaced)
        engine.listener.done(replaced)
        engine.listener.done(engine.keys.single())

        assertEquals(listOf(SpeechEvent.Spoken(2)), events)
    }

    @Test
    fun shouldStaySilentAfterBeingStopped() {
        val output = output()
        output.speak(1, "Hello")
        output.stop()

        engine.listener.progress(engine.keys.single(), 0, 5)
        engine.listener.done(engine.keys.single())

        assertEquals(emptyList<SpeechEvent>(), events)
        assertFalse(engine.speaking)
    }

    @Test
    fun shouldStopTheRemainingSentencesWhenOneFails() {
        output(maxLength = 12).speak(1, "It rains. Take a coat.")

        engine.listener.failed(engine.keys.first())

        assertEquals(listOf(SpeechEvent.SpeechFailed(1)), events)
        assertFalse(engine.speaking)
    }

    @Test
    fun shouldReleaseTheSpeakerOnlyAfterTheLastSentence() {
        output(maxLength = 12).speak(1, "It rains. Take a coat.")

        engine.listener.done(engine.keys.first())
        assertTrue(engine.speaking)

        engine.listener.done(engine.keys.last())
        assertFalse(engine.speaking)
    }

    @Test
    fun shouldFinishTheReplyInTheAutomaticVoiceWhenTheChosenOneFails() {
        output(maxLength = 12).speak(1, "It rains. Take a coat.", "en-gb-x-rjs-local")
        val (first, second) = engine.keys
        assertEquals("en-gb-x-rjs-local", engine.voice)

        engine.listener.done(first)
        engine.listener.failed(second)
        engine.listener.failed(second)

        assertEquals(null, engine.voice)
        assertEquals(listOf("Take a coat."), engine.texts)
        engine.listener.progress(engine.keys.single(), 0, 4)
        engine.listener.done(engine.keys.single())
        assertEquals(
            listOf(SpeechEvent.Progress(1, 10, 14), SpeechEvent.Spoken(1)),
            events
        )
    }

    @Test
    fun shouldFailWhenTheAutomaticVoiceFailsToo() {
        output().speak(1, "It rains.", "en-gb-x-rjs-local")

        engine.listener.failed(engine.keys.single())
        engine.listener.failed(engine.keys.single())

        assertEquals(listOf(SpeechEvent.SpeechFailed(1)), events)
        assertFalse(engine.speaking)
    }

    private fun output(maxLength: Int = 100) = SpeechOutput(engine, maxLength) { events += it }
}

private class FakeSpeechEngine : SpeechEngine {
    private var utterances = emptyList<Utterance>()
    lateinit var listener: SpeechEngine.Listener
    var voice: String? = null
    var speaking = false
    val texts get() = utterances.map { it.text }
    val keys get() = utterances.map { it.key }

    override fun speak(
        utterances: List<Utterance>,
        voice: String?,
        listener: SpeechEngine.Listener
    ) {
        this.utterances = utterances
        this.voice = voice
        this.listener = listener
        speaking = true
    }

    override fun stop() {
        speaking = false
    }

    override fun shutdown() {
        speaking = false
    }
}
