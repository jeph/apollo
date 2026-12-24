package io.jeph.apollo.assistant

import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.Lifecycle

internal class AssistantPrompts(private val activity: FragmentActivity) {
    private var closed: ((prompts: AssistantPrompts?) -> Unit)? = null
    private val launcher = activity.registerForActivityResult(StartActivityForResult()) { finish() }
    val visible get() = activity.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)

    /** Whether Android would ask for the [permission] again after it was refused. */
    fun mayAskAgain(permission: String) = activity.shouldShowRequestPermissionRationale(permission)

    /** Without a screen for the [prompt], [onClosed] gets null. */
    fun show(prompt: Intent, onClosed: (prompts: AssistantPrompts?) -> Unit) {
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
        callback(takeIf { available })
    }
}
