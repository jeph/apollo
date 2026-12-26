package io.jeph.apollo.overlay

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import androidx.core.content.ContextCompat

/** Calls [onAction] for each broadcast of one of the [actions] while registered. */
internal class ActionReceiver(
    private val context: Context,
    private vararg val actions: String,
    private val exported: Boolean = false,
    private val onAction: () -> Unit
) : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = onAction()

    fun register() {
        val flag =
            if (exported) ContextCompat.RECEIVER_EXPORTED else ContextCompat.RECEIVER_NOT_EXPORTED
        val filter = IntentFilter().apply { actions.forEach(::addAction) }
        ContextCompat.registerReceiver(context, this, filter, flag)
    }

    fun unregister() = context.unregisterReceiver(this)
}
