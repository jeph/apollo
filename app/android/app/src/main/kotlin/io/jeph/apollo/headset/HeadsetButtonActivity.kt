package io.jeph.apollo.headset

import android.app.Activity
import android.bluetooth.BluetoothDevice
import android.os.Bundle
import androidx.core.content.IntentCompat
import io.jeph.apollo.overlay.ApolloApplication

/** What Android's Bluetooth opens when the assistant button of a headset is pressed. */
class HeadsetButtonActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val device = IntentCompat.getParcelableExtra(
            intent,
            BluetoothDevice.EXTRA_DEVICE,
            BluetoothDevice::class.java
        )
        (application as ApolloApplication).headset.pressed(device)
        finish()
    }
}
