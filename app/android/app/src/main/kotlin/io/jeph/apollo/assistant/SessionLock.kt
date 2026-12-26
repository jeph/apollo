package io.jeph.apollo.assistant

import android.content.Intent
import android.service.voice.VoiceInteractionSession
import io.jeph.apollo.assistant.orb.BubbleStyle
import io.jeph.apollo.overlay.ActionReceiver

internal class SessionLock(
    private val session: VoiceInteractionSession,
    private val bubbleStyle: () -> BubbleStyle
) {
    private var panel: LockedPanel? = null
    private var leaving = false
    val shown get() = panel != null
    private val window get() = requireNotNull(session.window.window)

    // Android's lock screen is a separate app to the receiver.
    private val unlocked =
        ActionReceiver(session.context, Intent.ACTION_USER_PRESENT, exported = true) {
            if (!leaving) session.show(null, 0)
        }

    fun ask() {
        leaving = false
        val panel = panel ?: createPanel()
        window.setTouchable(true)
        panel.rise()
    }

    private fun createPanel(): LockedPanel {
        val panel = object : LockedPanel(session.layoutInflater.context, bubbleStyle()) {
            override fun onUnlock() = unlock()

            override fun onClose() = leave()
        }
        this.panel = panel
        session.setContentView(panel)
        unlocked.register()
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
        unlocked.unregister()
    }
}
