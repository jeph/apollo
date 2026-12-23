package io.jeph.apollo.speech

import android.content.Context
import android.speech.tts.TextToSpeech
import java.util.concurrent.Executor

internal class SpeechConnection(
    private val context: Context,
    private val worker: Executor,
    private val prepare: (TextToSpeech) -> Unit
) {
    private val waiting = mutableListOf<(TextToSpeech?) -> Unit>()
    private var connected = false
    var engine: TextToSpeech? = null
        private set

    fun use(action: (TextToSpeech?) -> Unit) {
        if (connected) {
            action(engine)
            return
        }
        waiting += action
        if (engine != null) return
        engine = TextToSpeech(context) { status -> worker.execute { onConnected(status) } }
    }

    fun close() {
        connected = false
        engine?.shutdown()
        engine = null
        answer(null)
    }

    private fun onConnected(status: Int) {
        val engine = engine ?: return
        if (status != TextToSpeech.SUCCESS) {
            close()
            return
        }
        connected = true
        prepare(engine)
        answer(engine)
    }

    private fun answer(engine: TextToSpeech?) {
        val actions = waiting.toList()
        waiting.clear()
        actions.forEach { it(engine) }
    }
}
