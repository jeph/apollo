package io.jeph.apollo.speech

import android.content.Context
import android.media.AudioAttributes
import android.net.ConnectivityManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import java.util.concurrent.Executor

private const val WATCH_MS = 1000L

private const val ALIAS_FEATURE = "legacySetLanguageVoice"

private class SpeechRequest(
    val utterances: List<Utterance>,
    val voice: String?,
    val listener: SpeechEngine.Listener
)

internal class AndroidSpeechEngine(context: Context, private val worker: Executor) :
    SpeechEngine,
    VoiceCatalog {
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
    private val network = context.getSystemService(ConnectivityManager::class.java)
    private val connection = SpeechConnection(context, worker) { engine ->
        engine.setAudioAttributes(attributes)
        engine.setOnUtteranceProgressListener(UtteranceEvents())
    }
    private var request: SpeechRequest? = null

    override val canDownload get() = network.activeNetwork != null

    override fun speak(
        utterances: List<Utterance>,
        voice: String?,
        listener: SpeechEngine.Listener
    ) = worker.execute {
        val next = SpeechRequest(utterances, voice, listener)
        request = next
        connection.use { engine -> if (request === next) start(engine, next) }
    }

    override fun stop() = worker.execute {
        request = null
        connection.engine?.stop()
        focus.release()
    }

    override fun shutdown() = worker.execute(::release)

    override fun voices(reply: (List<SpeechVoice>?) -> Unit) = worker.execute {
        connection.use { engine ->
            val voices = engine?.offlineVoices()?.keys?.toList()
            if (voices == null) connection.close()
            main.post { reply(voices) }
        }
    }

    // Android starts a download when a missing voice is selected.
    override fun download(name: String) = worker.execute {
        connection.use { engine ->
            engine?.voices?.find { it.name == name }?.let(engine::setVoice)
        }
    }

    private fun start(engine: TextToSpeech?, request: SpeechRequest) {
        val started = engine != null &&
            engine.useVoice(request.voice) &&
            focus.acquire() &&
            request.utterances.all {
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
                    connection.engine?.isSpeaking == true -> watch()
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
        connection.close()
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

private fun TextToSpeech.useVoice(chosen: String?): Boolean {
    val voices = offlineVoices().orEmpty()
    return voices.keys.forReply(chosen, deviceLanguage())
        .any { setVoice(voices[it]) == TextToSpeech.SUCCESS }
}

private fun TextToSpeech.offlineVoices(): Map<SpeechVoice, Voice>? {
    val voices = voices ?: return null
    val default = defaultVoice
    return voices.filterNot { it.isNetworkConnectionRequired }.associateBy {
        SpeechVoice(
            name = it.name,
            locale = it.locale,
            installed = TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features,
            quality = it.quality,
            latency = it.latency,
            default = it == default,
            alias = ALIAS_FEATURE in it.features
        )
    }
}
