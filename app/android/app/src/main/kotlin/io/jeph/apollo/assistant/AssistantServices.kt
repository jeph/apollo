package io.jeph.apollo.assistant

import android.content.Intent
import android.os.Bundle
import android.service.voice.VoiceInteractionService
import android.service.voice.VoiceInteractionSession
import android.service.voice.VoiceInteractionSessionService
import android.speech.RecognitionService
import android.speech.SpeechRecognizer
import io.jeph.apollo.overlay.ApolloApplication

class AssistantService : VoiceInteractionService()

class AssistantSessionService : VoiceInteractionSessionService() {
    override fun onNewSession(args: Bundle?): VoiceInteractionSession =
        AssistantSession(this, application as ApolloApplication)
}

// Android only accepts an assistant that declares a recognition service.
class AssistantRecognitionService : RecognitionService() {
    override fun onStartListening(intent: Intent, callback: Callback) =
        callback.error(SpeechRecognizer.ERROR_CLIENT)

    override fun onCancel(callback: Callback) = Unit

    override fun onStopListening(callback: Callback) = Unit
}
