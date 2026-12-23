package io.jeph.apollo.speech

import java.text.BreakIterator
import java.util.Locale

internal data class Utterance(val key: String, val text: String)

internal interface SpeechEngine {
    fun speak(utterances: List<Utterance>, voice: String?, listener: Listener)

    fun stop()

    fun shutdown()

    interface Listener {
        fun progress(key: String, start: Int, end: Int)

        fun done(key: String)

        fun failed(key: String)

        fun unavailable()
    }
}

internal class SpeechOutput(
    private val engine: SpeechEngine,
    private val maxLength: Int,
    private val emit: (SpeechEvent) -> Unit
) {
    private var current: Reading? = null
    private var issued = 0

    val reply get() = current?.reply

    fun speak(id: Int, text: String, voice: String? = null) {
        stop()
        val reading = Reading(id, text, voice)
        current = reading
        reading.start(from = 0)
    }

    fun stop() {
        if (current == null) return
        current = null
        engine.stop()
    }

    fun close() {
        current = null
        engine.shutdown()
    }

    private inner class Reading(
        private val id: Int,
        private val text: String,
        private var voice: String?
    ) : SpeechEngine.Listener {
        val reply = SpokenReply(text)
        private var offsets = emptyMap<String, Int>()

        fun start(from: Int) {
            val passages = passages(text, from, maxLength).associateBy { "${++issued}" }
            offsets = passages.mapValues { it.value.first }
            engine.speak(
                passages.map { (key, range) -> Utterance(key, text.substring(range)) },
                voice,
                this
            )
        }

        override fun progress(key: String, start: Int, end: Int) {
            if (current !== this) return
            val offset = offsets[key] ?: return
            val spokenTo = text.characterBoundary(offset + end, towards = 1)
            reply.progress(spokenTo)
            emit(
                SpeechEvent.Progress(
                    id,
                    text.characterBoundary(offset + start, towards = -1),
                    spokenTo
                )
            )
        }

        override fun done(key: String) {
            if (key == offsets.keys.last()) end(SpeechEvent.Spoken(id))
        }

        override fun failed(key: String) {
            val offset = offsets[key].takeIf { current === this } ?: return
            if (voice == null) {
                unavailable()
            } else {
                voice = null
                engine.stop()
                start(offset)
            }
        }

        override fun unavailable() = end(SpeechEvent.SpeechFailed(id))

        private fun end(event: SpeechEvent) {
            if (current !== this) return
            stop()
            emit(event)
        }
    }
}

private fun String.characterBoundary(index: Int, towards: Int): Int {
    val splitsSurrogatePair =
        index in 1..lastIndex && this[index - 1].isHighSurrogate() && this[index].isLowSurrogate()
    return if (splitsSurrogatePair) index + towards else index
}

private fun passages(text: String, from: Int, maxLength: Int): List<IntRange> {
    val boundaries = listOf(
        BreakIterator.getSentenceInstance(Locale.ROOT),
        BreakIterator.getWordInstance(Locale.ROOT),
        BreakIterator.getCharacterInstance(Locale.ROOT)
    ).onEach { it.setText(text) }
    val passages = mutableListOf<IntRange>()
    var start = from
    while (text.length - start > maxLength) {
        val end = boundaries.firstNotNullOf { boundary ->
            boundary.preceding(start + maxLength + 1).takeIf { it > start }
        }
        passages += start until end
        start = end
    }
    passages += start until text.length
    return passages
}
