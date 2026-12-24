package io.jeph.apollo.speech

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager

internal class SpeechFocus(context: Context, attributes: AudioAttributes, onLost: () -> Unit) {
    private val audio = context.getSystemService(AudioManager::class.java)
    private val request =
        AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
            .setAudioAttributes(attributes)
            .setOnAudioFocusChangeListener { change ->
                when (change) {
                    AudioManager.AUDIOFOCUS_LOSS,
                    AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> onLost()
                }
            }
            .build()

    fun acquire(): Boolean =
        audio.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED

    fun release() {
        audio.abandonAudioFocusRequest(request)
    }
}
