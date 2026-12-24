package io.jeph.apollo.live

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import androidx.annotation.RequiresApi

// Android would choose the earpiece, but nobody holds the phone to their ear for Live.
@RequiresApi(Build.VERSION_CODES.S)
private val DEVICES_BY_PREFERENCE = listOf(
    AudioDeviceInfo.TYPE_BLE_HEADSET,
    AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
    AudioDeviceInfo.TYPE_HEARING_AID,
    AudioDeviceInfo.TYPE_USB_HEADSET,
    AudioDeviceInfo.TYPE_WIRED_HEADSET,
    AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
    AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
)

@RequiresApi(Build.VERSION_CODES.S)
internal class VoiceCallAudio(context: Context) : CallAudio {
    private val audio = requireNotNull(context.getSystemService(AudioManager::class.java))
    private val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
        )
        .setOnAudioFocusChangeListener(::onFocusChange)
        .build()
    private var onInterruption: ((Interruption?) -> Unit)? = null
    private val route = CallRoute(CommunicationDevices(audio), DEVICES_BY_PREFERENCE)

    override fun open(onInterruption: (Interruption?) -> Unit): Boolean {
        if (audio.requestAudioFocus(focus) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) return false
        this.onInterruption = onInterruption
        enterCall()
        return true
    }

    override fun close() {
        leaveCall()
        audio.abandonAudioFocusRequest(focus)
    }

    private fun onFocusChange(change: Int) {
        val interruption = when (change) {
            AudioManager.AUDIOFOCUS_GAIN -> null
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> Interruption.BRIEF
            AudioManager.AUDIOFOCUS_LOSS -> Interruption.LASTING
            else -> return
        }
        if (interruption == null) enterCall() else leaveCall()
        onInterruption?.invoke(interruption)
    }

    private fun enterCall() {
        audio.mode = AudioManager.MODE_IN_COMMUNICATION
        route.open()
    }

    private fun leaveCall() {
        route.close()
        // Withdraws only Apollo's own request. Another app's mode comes back.
        audio.mode = AudioManager.MODE_NORMAL
    }
}

@RequiresApi(Build.VERSION_CODES.S)
private class CommunicationDevices(private val audio: AudioManager) : CallDevices {
    private var callback: AudioDeviceCallback? = null
    override val available get() =
        audio.availableCommunicationDevices.mapTo(mutableSetOf()) { it.type }

    override fun watch(onChange: () -> Unit) {
        unwatch()
        callback = object : AudioDeviceCallback() {
            override fun onAudioDevicesAdded(added: Array<AudioDeviceInfo>) = onChange()

            override fun onAudioDevicesRemoved(removed: Array<AudioDeviceInfo>) = onChange()
        }.also { audio.registerAudioDeviceCallback(it, null) }
    }

    override fun unwatch() {
        callback?.let(audio::unregisterAudioDeviceCallback)
        callback = null
    }

    override fun use(type: Int) {
        val device = audio.availableCommunicationDevices.find { it.type == type } ?: return
        audio.setCommunicationDevice(device)
    }

    override fun clear() = audio.clearCommunicationDevice()
}
