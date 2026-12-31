package io.jeph.apollo.control

import android.app.KeyguardManager
import android.os.SystemClock
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.boundsOnScreen
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers

/** Puts android control together for as long as Android keeps this service connected. */
internal fun ApolloAccessibilityService.control(
    app: ApolloApplication,
    scope: CoroutineScope
): ControlledPhone {
    // Other apps can take seconds to answer, and nodes are only read by one thread at a time.
    val reading = Dispatchers.IO.limitedParallelism(1)
    val windows = requireNotNull(getSystemService(WindowManager::class.java))
    val bubbles = { app.assistant.floatingBubbles.map { it.boundsOnScreen } }
    val openSheet = { app.assistant.sheet?.takeIf { it.shown } }
    lateinit var control: AndroidControl
    val listener = object : ControlOverlayListener {
        override fun onStop() = control.finish(AndroidControlError.STOPPED)

        override fun onResume() = control.resume()

        override fun onUserTouched() = control.userTouched()
    }
    val overlay = ControlOverlay(this, windows, bubbles, { openSheet() != null }, listener)
    val apps = PackageManagerApps(packageManager, reading)
    val shots = ServiceShots(this, scope, openSheet)
    val gaps = SheetGaps(this, reading, openSheet)
    val overlays = { (bubbles() + listOfNotNull(overlay.reach)).toSet() }
    val camera =
        ServiceCamera(this, windows, shots, reading, gaps, overlays, packageManager::labelOf)
    val ports = ControlPorts(
        eyes = ServiceEyes(
            this,
            windows,
            ScreenLister(packageManager::labelOf),
            reading,
            shots,
            gaps
        ),
        hands = ServiceHands(this, overlay.ownGesture, reading),
        apps = apps,
        display = overlay,
        camera = RetouchingCamera(camera, SystemClock::uptimeMillis),
        marks = MarkLayer(
            MarkWindow(this, windows),
            scope,
            density = { resources.displayMetrics.density },
            clearArea = overlay::clearArea
        ) { element ->
            currentAreaOf(element, windows.maximumWindowMetrics.bounds.toScreenArea(), reading)
        },
        presence = AssistantPresence(
            app.assistant,
            requireNotNull(getSystemService(KeyguardManager::class.java))
        )
    )
    val tools = ControlTools(ports)
    control = AndroidControl(scope, tools)
    onScreenOff = { control.finish(AndroidControlError.CLOSED) }
    onEvent = { event ->
        when (event.eventType) {
            AccessibilityEvent.TYPE_VIEW_SCROLLED -> tools.activity.scrolled()
            else -> tools.activity.changed()
        }
    }
    return ControlledPhone(this, control, tools, camera, reading)
}
