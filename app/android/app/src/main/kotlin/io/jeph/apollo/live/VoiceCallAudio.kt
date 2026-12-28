package io.jeph.apollo.live

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import androidx.core.content.ContextCompat
import io.jeph.apollo.headset.HeadsetHost

// Android would choose the earpiece, but nobody holds the phone to their ear for Live.
private val DEVICES_BY_PREFERENCE = listOf(
    AudioDeviceInfo.TYPE_BLE_HEADSET,
    AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
    AudioDeviceInfo.TYPE_HEARING_AID,
    AudioDeviceInfo.TYPE_USB_HEADSET,
    AudioDeviceInfo.TYPE_WIRED_HEADSET,
    AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
    AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
)

private val PHONE_CALL_MODES =
    setOf(AudioManager.MODE_RINGTONE, AudioManager.MODE_CALL_SCREENING, AudioManager.MODE_IN_CALL)

internal class VoiceCallAudio(
    private val context: Context,
    private val headset: () -> HeadsetHost
) : CallAudio {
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
    private var hasFocus = false
    private var inPhoneCall = false

    // Another app can have taken the focus before, and then Android doesn't report a phone call.
    private val modes = AudioManager.OnModeChangedListener { mode ->
        inPhoneCall = mode in PHONE_CALL_MODES
        if (inPhoneCall) headset().phoneRang()
        report()
    }
    private val route = CallRoute(CommunicationDevices(audio), DEVICES_BY_PREFERENCE)

    override fun open(onInterruption: (Interruption?) -> Unit): Boolean {
        if (audio.requestAudioFocus(focus) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) return false
        hasFocus = true
        inPhoneCall = false
        if (this.onInterruption == null) {
            audio.addOnModeChangedListener(ContextCompat.getMainExecutor(context), modes)
        }
        this.onInterruption = onInterruption
        enterCall()
        return true
    }

    override fun pause() = leaveCall()

    override fun resume() = enterCall()

    override fun close() {
        audio.removeOnModeChangedListener(modes)
        onInterruption = null
        leaveCall()
        audio.abandonAudioFocusRequest(focus)
    }

    private fun onFocusChange(change: Int) {
        hasFocus = when (change) {
            AudioManager.AUDIOFOCUS_GAIN -> true
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT, AudioManager.AUDIOFOCUS_LOSS -> false
            else -> return
        }
        report()
    }

    private fun report() {
        val interruption = when {
            inPhoneCall -> Interruption.PHONE_CALL
            !hasFocus -> Interruption.OTHER_SOUND
            else -> null
        }
        onInterruption?.invoke(interruption)
    }

    private fun enterCall() {
        val headset = headset()
        // Until then, the headset plays the sound of the press like music.
        if (headset.isOpening) return
        audio.mode = AudioManager.MODE_IN_COMMUNICATION
        // Android would end what the button of a headset started if Apollo chose a device itself.
        if (!headset.isOn) route.open()
    }

    private fun leaveCall() {
        route.close()
        // Withdraws only Apollo's own request. Another app's mode comes back.
        audio.mode = AudioManager.MODE_NORMAL
    }
}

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
