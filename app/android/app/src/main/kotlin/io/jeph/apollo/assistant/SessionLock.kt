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
    private var leaving = false
    val shown get() = panel != null
    private val window get() = requireNotNull(session.window.window)
    private val onUnlocked = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (!leaving) session.show(null, 0)
        }
    }

    fun ask() {
        if (!sessionCoversLockScreen) return unlock()
        leaving = false
        val panel = panel ?: createPanel()
        window.setTouchable(true)
        panel.rise()
    }

    private fun createPanel(): LockedPanel {
        val panel = object : LockedPanel(session.layoutInflater.context) {
            override fun onUnlock() = unlock()

            override fun onClose() = leave()
        }
        this.panel = panel
        session.setContentView(panel)
        ContextCompat.registerReceiver(
            session.context,
            onUnlocked,
            IntentFilter(Intent.ACTION_USER_PRESENT),
            // Android's lock screen is a separate app to the receiver.
            ContextCompat.RECEIVER_EXPORTED
        )
        return panel
    }

    fun leave() {
        val shownPanel = panel ?: return
        leaving = true
        window.setTouchable(false)
        shownPanel.sink { if (panel === shownPanel) session.hide() }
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
