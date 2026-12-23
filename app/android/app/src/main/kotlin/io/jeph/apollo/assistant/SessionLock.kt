package io.jeph.apollo.assistant

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.service.voice.VoiceInteractionSession
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat

@RequiresApi(Build.VERSION_CODES.S)
internal class SessionLock(private val session: VoiceInteractionSession) {
    private var panel: LockedPanel? = null
    val shown get() = panel != null
    private val onUnlocked = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = session.show(null, 0)
    }

    fun ask() {
        when {
            shown -> return
            sessionCoversLockScreen -> showPanel()
            else -> unlock()
        }
    }

    private fun showPanel() {
        val panel = object : LockedPanel(session.layoutInflater.context) {
            override fun onUnlock() = unlock()

            override fun onClose() = session.hide()
        }
        this.panel = panel
        requireNotNull(session.window.window).setTouchable(true)
        session.setContentView(panel)
        panel.rise()
        ContextCompat.registerReceiver(
            session.context,
            onUnlocked,
            IntentFilter(Intent.ACTION_USER_PRESENT),
            // Android's lock screen is a separate app to the receiver.
            ContextCompat.RECEIVER_EXPORTED
        )
    }

    private fun unlock() {
        session.context.startActivity(
            Intent(session.context, UnlockActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)
        )
        session.hide()
    }

    fun close() {
        if (!shown) return
        panel = null
        session.context.unregisterReceiver(onUnlocked)
    }
}
