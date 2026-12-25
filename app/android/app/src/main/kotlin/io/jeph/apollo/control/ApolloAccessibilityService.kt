package io.jeph.apollo.control

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityServiceInfo
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Rect
import android.os.Build
import android.view.accessibility.AccessibilityEvent
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import io.jeph.apollo.overlay.ApolloApplication

private const val NO_APP = "none"

/** Rests, without an accessibility event from Android, until something watches the screen. */
@RequiresApi(Build.VERSION_CODES.S)
class ApolloAccessibilityService : AccessibilityService() {
    private val host get() = (application as ApolloApplication).control
    private var awake: AccessibilityServiceInfo? = null
    private var isWatching = false
    internal var onEvent: ((AccessibilityEvent) -> Unit)? = null
    internal var onScreenOff: (() -> Unit)? = null

    /** Where phone control shows something on the display. */
    internal var overlayBounds: (() -> Rect?)? = null
    private val screenOff = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            onScreenOff?.invoke()
        }
    }

    override fun onCreate() {
        super.onCreate()
        ContextCompat.registerReceiver(
            this,
            screenOff,
            IntentFilter(Intent.ACTION_SCREEN_OFF),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
    }

    override fun onServiceConnected() {
        awake = serviceInfo
        rest()
        host.connected(this)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (isWatching && event.packageName != packageName) onEvent?.invoke(event)
    }

    override fun onInterrupt() = Unit

    override fun onUnbind(intent: Intent?): Boolean {
        host.disconnected(this)
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        unregisterReceiver(screenOff)
        host.disconnected(this)
        super.onDestroy()
    }

    internal fun watch(on: Boolean) {
        if (isWatching == on) return
        isWatching = on
        if (on) serviceInfo = awake else rest()
    }

    /** Otherwise Android may answer with nodes from before the service watched the screen. */
    internal fun forgetNodes() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            clearCache()
        } else {
            serviceInfo = awake
        }
    }

    /**
     * Keeps the event types. Chrome checks them only now and then, and with none it gives a page
     * reduced accessibility, in which clicks do nothing.
     */
    private fun rest() {
        serviceInfo = serviceInfo.apply {
            packageNames = arrayOf(NO_APP)
            flags = 0
        }
    }
}
