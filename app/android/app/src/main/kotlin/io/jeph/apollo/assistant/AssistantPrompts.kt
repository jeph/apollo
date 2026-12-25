package io.jeph.apollo.assistant

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.SystemClock
import android.provider.Settings
import androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.Lifecycle

internal enum class PromptEnd { UNAVAILABLE, CLOSED, MICROPHONE_BLOCKED }

internal class AssistantPrompts(private val activity: FragmentActivity) {
    private var closed: ((PromptEnd) -> Unit)? = null
    private var refusedBefore = false
    private var shownAt = 0L
    private val launcher = activity.registerForActivityResult(StartActivityForResult()) {
        finish(if (stoppedAsking()) PromptEnd.MICROPHONE_BLOCKED else PromptEnd.CLOSED)
    }

    /** Android asks again after the first refusal, but not after the second. */
    private val refusedOnce
        get() = activity.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO)

    /** Android's settings hide Apollo, and the user comes back from them. */
    var leadsAway = false
        private set
    val visible get() = activity.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)

    fun show(prompt: Intent, onClosed: (PromptEnd) -> Unit) {
        cancel()
        closed = onClosed
        refusedBefore = refusedOnce
        shownAt = SystemClock.elapsedRealtime()
        leadsAway = prompt.action == Settings.ACTION_MANAGE_OVERLAY_PERMISSION
        try {
            launcher.launch(prompt)
        } catch (_: ActivityNotFoundException) {
            finish(PromptEnd.UNAVAILABLE)
        }
    }

    fun cancel() = finish(PromptEnd.CLOSED)

    /**
     * Closing the first dialog without an answer looks the same as Android no longer asking, except
     * that nobody closes a dialog that fast.
     */
    private fun stoppedAsking() = !refusedOnce &&
        (refusedBefore || SystemClock.elapsedRealtime() - shownAt < FASTEST_ANSWER_MS)

    private fun finish(end: PromptEnd) {
        val callback = closed ?: return
        closed = null
        callback(end)
    }
}

private const val FASTEST_ANSWER_MS = 1_000L
