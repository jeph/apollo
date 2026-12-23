package io.jeph.apollo.speech

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.annotation.RequiresApi

private const val QUIET_DB = -2f
private const val LOUD_DB = 10f
private const val NO_SPEECH_MS = 5000

internal fun recognitionIntent(language: String): Intent =
    Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        .putExtra(
            RecognizerIntent.EXTRA_LANGUAGE_MODEL,
            RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
        )
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
        .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private fun Intent.listenThroughPauses(): Intent = putExtra(
    RecognizerIntent.EXTRA_SEGMENTED_SESSION,
    RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS
).putExtra(
    RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS,
    NO_SPEECH_MS
)

internal class OnDeviceRecognizer(
    private val context: Context,
    private val connection: RecognizerConnection,
    private val language: RecognitionLanguage
) : Recognizer {
    private class Start(val listener: Recognizer.Listener)

    private var starting: Start? = null
    private var stopRecording = {}

    override fun start(listener: Recognizer.Listener, cancelEcho: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || !connection.available) {
            listener.failure(ListenFailure.UNAVAILABLE)
            return
        }
        val start = Start(listener)
        starting = start
        language.status { status ->
            if (starting !== start) return@status
            starting = null
            when (status.recognition) {
                Recognition.READY -> start(status.tag, listener, cancelEcho)
                Recognition.DOWNLOAD -> listener.failure(ListenFailure.LANGUAGE)
                Recognition.UNSUPPORTED -> listener.failure(ListenFailure.UNAVAILABLE)
            }
        }
    }

    override fun finish() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || abandonStart()) return
        stopRecording()
        connection.open().stopListening()
    }

    override fun cancel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || abandonStart()) return
        stopRecording()
        connection.open().cancel()
    }

    override fun close() {
        starting = null
        stopRecording()
        connection.close()
    }

    @RequiresApi(Build.VERSION_CODES.S)
    private fun start(tag: String, listener: Recognizer.Listener, cancelEcho: Boolean) {
        val intent = recognitionIntent(tag)
        stopRecording = {}
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (cancelEcho) {
                val microphone = EchoCancelledMicrophone(context)
                microphone.addTo(intent)
                stopRecording = microphone::close
            } else {
                intent.listenThroughPauses()
            }
        }
        val recognizer = connection.open()
        recognizer.setRecognitionListener(
            Callbacks(EndOfRecording(listener, stopRecording), connection)
        )
        recognizer.startListening(intent)
    }

    private fun abandonStart(): Boolean {
        val start = starting ?: return false
        starting = null
        start.listener.failure(ListenFailure.SILENCE)
        return true
    }
}

private class EndOfRecording(
    private val listener: Recognizer.Listener,
    private val stopRecording: () -> Unit
) : Recognizer.Listener by listener {
    override fun result(text: String?) {
        stopRecording()
        listener.result(text)
    }

    override fun failure(reason: ListenFailure) {
        stopRecording()
        listener.failure(reason)
    }
}

private class Callbacks(
    private val listener: Recognizer.Listener,
    private val connection: RecognizerConnection
) : RecognitionListener {
    override fun onPartialResults(results: Bundle?) = listener.partial(results.transcript())

    override fun onSegmentResults(segmentResults: Bundle) =
        listener.segment(segmentResults.transcript())

    override fun onEndOfSegmentedSession() = listener.result(null)

    override fun onResults(results: Bundle?) = listener.result(results.transcript())

    override fun onError(error: Int) {
        if (error == SpeechRecognizer.ERROR_SERVER_DISCONNECTED) connection.close()
        listener.failure(
            when (error) {
                SpeechRecognizer.ERROR_NO_MATCH,
                SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> ListenFailure.SILENCE

                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> ListenFailure.PERMISSION

                SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED,
                SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> ListenFailure.LANGUAGE

                else -> ListenFailure.FAILED
            }
        )
    }

    override fun onRmsChanged(rmsdB: Float) =
        listener.level(((rmsdB - QUIET_DB) / (LOUD_DB - QUIET_DB)).coerceIn(0f, 1f))

    override fun onReadyForSpeech(params: Bundle?) = listener.ready()

    override fun onBeginningOfSpeech() = Unit

    override fun onBufferReceived(buffer: ByteArray?) = Unit

    override fun onEndOfSpeech() = Unit

    override fun onEvent(eventType: Int, params: Bundle?) = Unit
}

private fun Bundle?.transcript() =
    this?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
