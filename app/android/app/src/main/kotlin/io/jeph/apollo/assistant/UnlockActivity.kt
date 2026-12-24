package io.jeph.apollo.assistant

import android.app.Activity
import android.app.KeyguardManager
import android.os.Bundle
import io.jeph.apollo.overlay.ApolloApplication

class UnlockActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val keyguard = requireNotNull(getSystemService(KeyguardManager::class.java))
        if (!keyguard.isKeyguardLocked) return openSheet()
        keyguard.requestDismissKeyguard(this, UnlockResult())
    }

    private fun openSheet() {
        val assistant = (application as ApolloApplication).assistant
        assistant.bubble.service?.showSession(Bundle(), 0)
        finishAndRemoveTask()
    }

    private inner class UnlockResult : KeyguardManager.KeyguardDismissCallback() {
        override fun onDismissSucceeded() = openSheet()

        override fun onDismissCancelled() = finishAndRemoveTask()

        override fun onDismissError() = finishAndRemoveTask()
    }
}
