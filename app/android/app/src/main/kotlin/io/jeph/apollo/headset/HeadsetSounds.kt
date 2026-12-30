package io.jeph.apollo.headset

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import io.jeph.apollo.R

/** The headset goes back from its microphone to playing music meanwhile. */
private const val AFTER_CALL_MS = 700L

/** Two sounds in a row would say nothing more than the second one. */
private const val LISTENING_WITHIN_MS = 300L

private val HEADSETS = setOf(
    AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
    AudioDeviceInfo.TYPE_BLE_HEADSET,
    AudioDeviceInfo.TYPE_HEARING_AID
)

/** Heard only in the headset, as nobody looks at the screen. */
internal class HeadsetSounds(private val context: Context) {
    private val audio = requireNotNull(context.getSystemService(AudioManager::class.java))
    private val main = Handler(Looper.getMainLooper())

    private val pressed = Runnable { playInCall(R.raw.headset_pressed) }

    fun opened() {
        val _ = main.postDelayed(pressed, LISTENING_WITHIN_MS)
    }

    fun listening() {
        main.removeCallbacks(pressed)
        playInCall(R.raw.headset_listening)
    }

    fun ended() = afterCall(R.raw.headset_ended)

    fun problem() = afterCall(R.raw.headset_problem)

    private fun playInCall(sound: Int) =
        play(sound, AudioAttributes.USAGE_VOICE_COMMUNICATION, null)

    private fun afterCall(sound: Int) {
        main.removeCallbacks(pressed)
        val _ = main.postDelayed({ playToHeadset(sound) }, AFTER_CALL_MS)
    }

    private fun playToHeadset(sound: Int) {
        val headset = audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            .find { it.type in HEADSETS }
        // Otherwise a phone call has taken over.
        val isFree = audio.mode == AudioManager.MODE_NORMAL
        if (headset != null && isFree) play(sound, AudioAttributes.USAGE_ASSISTANT, headset)
    }

    private fun play(sound: Int, usage: Int, headset: AudioDeviceInfo?) {
        val attributes = AudioAttributes.Builder()
            .setUsage(usage)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val player = MediaPlayer.create(context, sound, attributes, audio.generateAudioSessionId())
        player?.apply {
            preferredDevice = headset
            setOnCompletionListener(MediaPlayer::release)
            start()
        }
    }
}
