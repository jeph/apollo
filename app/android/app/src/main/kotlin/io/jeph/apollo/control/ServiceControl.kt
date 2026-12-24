package io.jeph.apollo.control

import android.app.KeyguardManager
import android.graphics.Rect
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import androidx.annotation.RequiresApi
import io.jeph.apollo.overlay.ApolloApplication
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers

/** Puts phone control together for as long as Android keeps this service connected. */
@RequiresApi(Build.VERSION_CODES.S)
internal fun ApolloAccessibilityService.control(
    app: ApolloApplication,
    scope: CoroutineScope
): PhoneControl {
    // Other apps can take seconds to answer, and nodes are only read by one thread at a time.
    val reading = Dispatchers.IO.limitedParallelism(1)
    val windows = requireNotNull(getSystemService(WindowManager::class.java))
    val bubbles = { app.assistant.floatingBubbles.map { it.boundsOnScreen } }
    val openSheet = { app.assistant.sheet?.takeIf { it.shown } }
    val listener = SessionControls()
    val overlay = ControlOverlay(this, windows, bubbles, { openSheet() != null }, listener)
    val apps = PackageManagerApps(packageManager, reading)
    val shots = ServiceShots(this, scope)
    val apolloBounds = {
        (bubbles() + listOfNotNull(overlay.reach)).toSet().takeIf { openSheet() == null }
    }
    val ports = ControlPorts(
        eyes = ServiceEyes(
            this,
            windows,
            ScreenLister(apps::labelOf),
            reading,
            ScreenSecrecy(this, shots, reading),
            openSheet
        ),
        hands = ServiceHands(this, overlay.ownGesture, reading),
        apps = apps,
        display = ServiceDisplay(overlay),
        camera = RetouchingCamera(
            ServiceCamera(this, windows, shots, reading, apolloBounds, apps::labelOf),
            SystemClock::uptimeMillis,
            isSupported = ServiceShots.seesSingleWindows
        ),
        presence = AssistantPresence(
            app.assistant,
            requireNotNull(getSystemService(KeyguardManager::class.java))
        )
    )
    val tools = ControlTools(ports)
    val control = PhoneControl(scope, tools)
    listener.control = control
    onScreenOff = { control.finish(PhoneError.CLOSED) }
    onEvent = { event ->
        when (event.eventType) {
            AccessibilityEvent.TYPE_VIEW_SCROLLED -> tools.activity.scrolled()
            else -> tools.activity.changed()
        }
    }
    return control
}

private val View.boundsOnScreen: Rect
    get() {
        val corner = IntArray(2)
        getLocationOnScreen(corner)
        return Rect(corner[0], corner[1], corner[0] + width, corner[1] + height)
    }

private class SessionControls : ControlOverlayListener {
    var control: PhoneControl? = null

    override fun onStop() {
        control?.finish(PhoneError.STOPPED)
    }

    override fun onResume() {
        control?.resume()
    }

    override fun onUserTouched() {
        control?.userTouched()
    }
}
