package io.jeph.apollo.speech

import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import java.util.Locale
import java.util.concurrent.Executor

private const val WATCH_MS = 1000L

private class SpeechRequest(val utterances: List<Utterance>, val listener: SpeechEngine.Listener)

internal class AndroidSpeechEngine(private val context: Context, private val worker: Executor) :
    SpeechEngine {
    private val main = Handler(Looper.getMainLooper())
    private val attributes = AudioAttributes.Builder()
        .setUsage(
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE
            } else {
                AudioAttributes.USAGE_ASSISTANT
            }
        )
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
        .build()
    private val focus = SpeechFocus(context, attributes) {
        worker.execute { notify { unavailable() } }
    }
    private var engine: TextToSpeech? = null
    private var connected = false
    private var request: SpeechRequest? = null

    override fun speak(utterances: List<Utterance>, listener: SpeechEngine.Listener) =
        worker.execute {
            request = SpeechRequest(utterances, listener)
            when {
                engine == null -> connect()
                connected -> start()
            }
        }

    override fun stop() = worker.execute {
        request = null
        engine?.stop()
        focus.release()
    }

    override fun shutdown() = worker.execute(::release)

    private fun connect() {
        engine = TextToSpeech(context) { status -> worker.execute { onConnected(status) } }
    }

    private fun onConnected(status: Int) {
        val engine = engine ?: return
        if (status != TextToSpeech.SUCCESS) {
            fail()
            return
        }
        connected = true
        engine.setAudioAttributes(attributes)
        engine.setOnUtteranceProgressListener(UtteranceEvents())
        start()
    }

    private fun start() {
        val engine = engine ?: return
        val utterances = request?.utterances ?: return
        val voice = engine.offlineVoice(deviceLanguage())
        val started = voice != null &&
            engine.setVoice(voice) == TextToSpeech.SUCCESS &&
            focus.acquire() &&
            utterances.all {
                engine.speak(it.text, TextToSpeech.QUEUE_ADD, null, it.key) == TextToSpeech.SUCCESS
            }
        if (started) watch() else fail()
    }

    // TextToSpeech reports nothing when its engine dies, but then stops claiming to speak. It can
    // also claim that for a moment between two utterances.
    private fun watch(quietChecks: Int = 0) {
        val watched = request
        main.postDelayed({
            worker.execute {
                when {
                    request !== watched -> Unit
                    engine?.isSpeaking == true -> watch()
                    quietChecks == 0 -> watch(quietChecks = 1)
                    else -> fail()
                }
            }
        }, WATCH_MS)
    }

    private fun fail() {
        notify { unavailable() }
        release()
    }

    private fun release() {
        request = null
        connected = false
        engine?.shutdown()
        engine = null
        focus.release()
    }

    private fun notify(event: SpeechEngine.Listener.() -> Unit) {
        val listener = request?.listener ?: return
        main.post { listener.event() }
    }

    private inner class UtteranceEvents : UtteranceProgressListener() {
        override fun onStart(utteranceId: String) = Unit

        override fun onRangeStart(utteranceId: String, start: Int, end: Int, frame: Int) =
            worker.execute { notify { progress(utteranceId, start, end) } }

        override fun onDone(utteranceId: String) = worker.execute { notify { done(utteranceId) } }

        override fun onStop(utteranceId: String, interrupted: Boolean) = failed(utteranceId)

        @Deprecated("Deprecated in Java")
        override fun onError(utteranceId: String) = failed(utteranceId)

        private fun failed(utteranceId: String) = worker.execute { notify { failed(utteranceId) } }
    }
}

private fun TextToSpeech.offlineVoice(device: Locale): Voice? {
    val default = defaultVoice
    return voices.orEmpty()
        .filter {
            it.locale.language == device.language &&
                !it.isNetworkConnectionRequired &&
                TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features
        }
        .maxWithOrNull(
            compareBy(
                { it.locale.country == device.country },
                { it.quality },
                { it == default },
                { -it.latency }
            )
        )
}
