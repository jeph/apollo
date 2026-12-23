package io.jeph.apollo.assistant

import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.Lifecycle

internal class AssistantPrompts(private val activity: FragmentActivity) {
    private var closed: ((available: Boolean) -> Unit)? = null
    private val launcher = activity.registerForActivityResult(StartActivityForResult()) { finish() }
    val visible get() = activity.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)

    fun show(prompt: Intent, onClosed: (available: Boolean) -> Unit) {
        finish()
        closed = onClosed
        try {
            launcher.launch(prompt)
        } catch (_: ActivityNotFoundException) {
            finish(available = false)
        }
    }

    fun cancel() = finish()

    private fun finish(available: Boolean = true) {
        val callback = closed ?: return
        closed = null
        callback(available)
    }
}
