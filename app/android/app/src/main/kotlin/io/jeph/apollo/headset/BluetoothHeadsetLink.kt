package io.jeph.apollo.headset

import android.Manifest
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHeadset
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import androidx.annotation.RequiresPermission
import androidx.core.content.ContextCompat
import androidx.core.content.IntentCompat

/** Connects to Android's Bluetooth with the first press and stays connected to it. */
internal class BluetoothHeadsetLink(
    private val context: Context,
    private val onAudioChanged: (hasOpened: Boolean) -> Unit
) : HeadsetLink {
    private var headset: BluetoothHeadset? = null
    private var isConnecting = false
    private var owesAnswer = false

    /** Android 16 QPR2 and later name it in the press, and its audio names it before that. */
    private var pressed: BluetoothDevice? = null

    fun pressedBy(device: BluetoothDevice?) {
        pressed = device
    }

    override fun answer() {
        owesAnswer = true
        if (headset != null) payAnswer() else connect()
    }

    override val hasAudio
        get() = try {
            headset?.run { connectedDevices.any(::isAudioConnected) } == true
        } catch (_: SecurityException) {
            false
        }

    override fun start(): Boolean {
        if (headset == null) connect()
        return recognizeVoice(true)
    }

    override fun stop() = recognizeVoice(false)

    /** While a headset waits for its answer, Android uses that one instead of another. */
    private fun recognizeVoice(isOn: Boolean): Boolean = try {
        val headset = headset
        val device = headset?.let(::device)
        pressed = device ?: pressed
        when {
            headset == null || device == null -> false
            isOn -> headset.startVoiceRecognition(device)
            else -> headset.stopVoiceRecognition(device)
        }
    } catch (_: SecurityException) {
        // "Nearby devices" can be taken away from Apollo at any time.
        false
    }

    @RequiresPermission(Manifest.permission.BLUETOOTH_CONNECT)
    private fun device(headset: BluetoothHeadset): BluetoothDevice? {
        val connected = headset.connectedDevices
        return connected.find(headset::isAudioConnected)
            ?: pressed.takeIf { it in connected }
            ?: connected.firstOrNull()
    }

    private fun payAnswer() {
        if (!owesAnswer) return
        owesAnswer = false
        // Before Android 16 QPR2, a stop alone doesn't take the request away.
        val _ = recognizeVoice(true)
        val _ = stop()
    }

    private fun connect() {
        if (isConnecting) return
        val adapter = context.getSystemService(BluetoothManager::class.java)?.adapter
        isConnecting =
            adapter?.getProfileProxy(context, connection, BluetoothProfile.HEADSET) == true
        if (!isConnecting) return
        ContextCompat.registerReceiver(
            context,
            audioReceiver,
            IntentFilter(BluetoothHeadset.ACTION_AUDIO_STATE_CHANGED),
            // Android's Bluetooth is a separate app to the receiver.
            ContextCompat.RECEIVER_EXPORTED
        )
    }

    private val connection = object : BluetoothProfile.ServiceListener {
        override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
            headset = proxy as BluetoothHeadset
            payAnswer()
        }

        override fun onServiceDisconnected(profile: Int) {
            headset = null
            onAudioChanged(false)
        }
    }

    private val audioReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val device = IntentCompat.getParcelableExtra(
                intent,
                BluetoothDevice.EXTRA_DEVICE,
                BluetoothDevice::class.java
            )
            val state = intent.getIntExtra(BluetoothProfile.EXTRA_STATE, 0)
            if (state != BluetoothHeadset.STATE_AUDIO_DISCONNECTED) pressed = device
            onAudioChanged(state == BluetoothHeadset.STATE_AUDIO_CONNECTED)
        }
    }
}
