package io.jeph.apollo.speech

import android.content.Context
import android.speech.SpeechRecognizer

// Android disconnects the recognition service for the whole app when an idle recognizer is
// destroyed, which fails requests made through any other. All requests share this one instead.
internal class RecognizerConnection(private val context: Context) {
    private var recognizer: SpeechRecognizer? = null

    val available get() = SpeechRecognizer.isOnDeviceRecognitionAvailable(context)

    fun open(): SpeechRecognizer = recognizer
        ?: SpeechRecognizer.createOnDeviceSpeechRecognizer(context).also { recognizer = it }

    fun close() {
        recognizer?.destroy()
        recognizer = null
    }
}
