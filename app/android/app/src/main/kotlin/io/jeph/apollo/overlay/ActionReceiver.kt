package io.jeph.apollo.overlay

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import androidx.core.content.ContextCompat

/** Calls [onAction] for each broadcast of [action] while registered. */
internal class ActionReceiver(
    private val context: Context,
    private val action: String,
    private val exported: Boolean = false,
    private val onAction: () -> Unit
) : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = onAction()

    fun register() {
        val flag =
            if (exported) ContextCompat.RECEIVER_EXPORTED else ContextCompat.RECEIVER_NOT_EXPORTED
        ContextCompat.registerReceiver(context, this, IntentFilter(action), flag)
    }

    fun unregister() = context.unregisterReceiver(this)
}
