package io.jeph.apollo.assistant

import android.app.Activity
import android.app.KeyguardManager
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.WindowManager
import androidx.annotation.ChecksSdkIntAtLeast
import androidx.annotation.RequiresApi
import androidx.core.view.WindowCompat
import io.jeph.apollo.overlay.ApolloApplication

// Android 12 draws the assistant's own window underneath the lock screen.
@get:ChecksSdkIntAtLeast(api = Build.VERSION_CODES.TIRAMISU)
internal val sessionCoversLockScreen
    get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU

@RequiresApi(Build.VERSION_CODES.S)
class UnlockActivity : Activity() {
    private var panel: LockedPanel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (sessionCoversLockScreen) dismissLock() else showPanel()
    }

    private fun showPanel() {
        setShowWhenLocked(true)
        window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WALLPAPER)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        val panel = object : LockedPanel(this) {
            override fun onUnlock() = dismissLock()

            override fun onClose() = sink(::finishAndRemoveTask)
        }
        this.panel = panel
        setContentView(panel)
        panel.rise()
    }

    override fun onNewIntent(intent: Intent?) {
        super.onNewIntent(intent)
        panel?.rise()
    }

    override fun onKeyUp(keyCode: Int, event: KeyEvent?): Boolean {
        val panel = panel
        if (keyCode != KeyEvent.KEYCODE_BACK || panel == null) return super.onKeyUp(keyCode, event)
        panel.onClose()
        return true
    }

    private fun dismissLock() {
        val keyguard = requireNotNull(getSystemService(KeyguardManager::class.java))
        if (!keyguard.isKeyguardLocked) return openSheet()
        keyguard.requestDismissKeyguard(this, UnlockResult())
    }

    private fun openSheet() {
        val assistant = (application as ApolloApplication).assistant
        assistant.bubble.service?.showSession(Bundle(), 0)
        finishAndRemoveTask()
    }

    override fun onStop() {
        super.onStop()
        if (!sessionCoversLockScreen) finishAndRemoveTask()
    }

    private inner class UnlockResult : KeyguardManager.KeyguardDismissCallback() {
        override fun onDismissSucceeded() = openSheet()

        override fun onDismissCancelled() = finishAndRemoveTask()

        override fun onDismissError() = finishAndRemoveTask()
    }
}
