package io.jeph.apollo.assistant

import android.os.Build
import android.service.voice.VoiceInteractionSession
import android.service.voice.VoiceInteractionSession.SHOW_WITH_SCREENSHOT
import androidx.annotation.RequiresApi

/** Shows the session unseen, so that Hermes can look while only the bubble floats. */
@RequiresApi(Build.VERSION_CODES.S)
internal class SessionLook(
    private val session: VoiceInteractionSession,
    private val host: AssistantHost,
    private val lock: SessionLock
) {
    private val captures = host.captures
    private val stage = LookStage(session, host::floatingBubbles) {
        captures.leaveStage()
        session.hide()
    }

    fun prepare() {
        if (captures.staged || host.sheet?.shown == true || lock.shown) return
        val panel = requireNotNull(session.window.window)
        session.setUiEnabled(true)
        panel.setTouchable(false)
        // A window under the status bar would change the colour of its icons.
        panel.setLayout(1, 1)
        session.content.alpha = 0f
    }

    fun onShown(showFlags: Int) = when {
        captures.staged -> captures.onShown(allowed = showFlags and SHOW_WITH_SCREENSHOT != 0)

        lock.shown -> captures.close()

        // The sheet takes over a waiting capture as soon as it has finished moving.
        host.sheet?.shown == true -> Unit

        else -> start()
    }

    fun start() {
        // A look can begin before the sheet that is closing reports that it has closed.
        if (captures.staged) return
        if (captures.waiting && host.floating) {
            captures.enter(stage)
            return
        }
        if (captures.waiting) captures.close()
        session.hide()
    }
}
