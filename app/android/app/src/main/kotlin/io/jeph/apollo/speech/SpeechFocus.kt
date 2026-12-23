package io.jeph.apollo.speech

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build

internal class SpeechFocus(context: Context, attributes: AudioAttributes, onLost: () -> Unit) {
    private val audio = context.getSystemService(AudioManager::class.java)
    private val request = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
        null
    } else {
        AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
            .setAudioAttributes(attributes)
            .setOnAudioFocusChangeListener { change ->
                when (change) {
                    AudioManager.AUDIOFOCUS_LOSS,
                    AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> onLost()
                }
            }
            .build()
    }

    fun acquire(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        val result = audio.requestAudioFocus(requireNotNull(request))
        return result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    fun release() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        audio.abandonAudioFocusRequest(requireNotNull(request))
    }
}
