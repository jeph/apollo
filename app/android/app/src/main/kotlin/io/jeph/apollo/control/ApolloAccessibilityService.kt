package io.jeph.apollo.control

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityServiceInfo
import android.content.Intent
import android.graphics.Rect
import android.view.accessibility.AccessibilityEvent
import io.jeph.apollo.overlay.ActionReceiver
import io.jeph.apollo.overlay.ApolloApplication

private const val NO_APP = "none"

/** Rests, without an accessibility event from Android, until something watches the screen. */
class ApolloAccessibilityService : AccessibilityService() {
    private val host get() = (application as ApolloApplication).control
    private var awake: AccessibilityServiceInfo? = null
    private var isWatching = false
    internal var onEvent: ((AccessibilityEvent) -> Unit)? = null
    internal var onScreenOff: (() -> Unit)? = null

    /** Where phone control shows something on the display. */
    internal var overlayBounds: (() -> Rect?)? = null
    private val screenOff =
        ActionReceiver(this, Intent.ACTION_SCREEN_OFF) { onScreenOff?.invoke() }

    override fun onCreate() {
        super.onCreate()
        screenOff.register()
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
        screenOff.unregister()
        host.disconnected(this)
        super.onDestroy()
    }

    internal fun watch(on: Boolean) {
        if (isWatching == on) return
        isWatching = on
        if (on) serviceInfo = awake else rest()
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
