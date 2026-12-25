package io.jeph.apollo.live.screen

import android.app.Activity
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.core.content.ContextCompat
import io.jeph.apollo.overlay.overlayContext

private const val TAG = "ProjectedScreen"

/** Captures the screen or the one app the user chose. Main thread only. */
internal class ProjectedScreen(
    app: Context,
    private val own: OwnWindows,
    private val isTakingScreenshot: () -> Boolean
) : ScreenCapture<Intent> {
    private val context by lazy { app.overlayContext() }
    private var projected: Projected? = null

    override fun open(grant: Intent, onEvent: (ScreenEvent) -> Unit): Boolean {
        val projections =
            requireNotNull(context.getSystemService(MediaProjectionManager::class.java))
        try {
            val projection = projections.getMediaProjection(Activity.RESULT_OK, grant)
            if (projection != null) {
                projected = Projected(context, projection, own, isTakingScreenshot, onEvent)
                projected?.start()
                return true
            }
        } catch (error: SecurityException) {
            Log.w(TAG, "Android took back its permission", error)
        } catch (error: IllegalStateException) {
            Log.w(TAG, "Cannot capture the screen", error)
        }
        close()
        return false
    }

    override fun look(onLook: (ScreenLook?) -> Unit) {
        projected?.look(onLook) ?: onLook(null)
    }

    override fun close() {
        projected?.close()
        projected = null
    }
}

/**
 * Android's side of the capture stays on the main thread, and so does [display]. The frames are
 * watched on a thread of their own, for which the main thread never waits.
 */
private class Projected(
    private val context: Context,
    private val projection: MediaProjection,
    own: OwnWindows,
    private val isTakingScreenshot: () -> Boolean,
    onEvent: (ScreenEvent) -> Unit
) : MediaProjection.Callback() {
    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("ScreenCapture").apply { start() }
    private val capture = Handler(thread.looper)
    private val findings = ScreenFindings(onEvent)
    private val keyguard = requireNotNull(context.getSystemService(KeyguardManager::class.java))
    private val frames = ScreenFrames(context, capture, own, { watch.frameArrived() }, ::resize)
    private val watch: ScreenWatch = ScreenWatch(frames, HandlerClock(capture)) { event ->
        main.post { findings.tell(event) }
    }
    private var display: VirtualDisplay? = null
    private val density get() = context.resources.configuration.densityDpi
    private val onScreenOff = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) =
            findings.tell(ScreenEvent.Ended(ScreenEnd.LOCKED))
    }

    fun start() {
        projection.registerCallback(this, main)
        ContextCompat.registerReceiver(
            context,
            onScreenOff,
            IntentFilter(Intent.ACTION_SCREEN_OFF),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
        val surface = frames.open(frames.content.width(), frames.content.height())
        display = projection.createVirtualDisplay(
            "Apollo Live",
            frames.size.width,
            frames.size.height,
            density,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            surface,
            null,
            null
        )
    }

    fun look(onLook: (ScreenLook?) -> Unit) {
        val answer = findings.ask(onLook)
        capture.post { watch.look { look -> main.post { answer(look) } } }
    }

    private fun resize(width: Int, height: Int) {
        if (width == frames.content.width() && height == frames.content.height()) return
        val surface = frames.open(width, height)
        val size = frames.size
        main.post {
            // Resizing makes Android fit the content into the surface, so the new one goes first.
            display?.surface = surface
            display?.resize(size.width, size.height, density)
        }
        watch.startOver()
    }

    override fun onCapturedContentResize(width: Int, height: Int) {
        capture.post { resize(width, height) }
    }

    override fun onCapturedContentVisibilityChanged(isVisible: Boolean) {
        capture.post { watch.setHidden(!isVisible) }
    }

    override fun onStop() {
        val end = when {
            keyguard.isKeyguardLocked -> ScreenEnd.LOCKED
            isTakingScreenshot() -> ScreenEnd.SCREENSHOT
            else -> ScreenEnd.STOPPED
        }
        findings.tell(ScreenEvent.Ended(end))
    }

    fun close() {
        findings.close()
        projection.unregisterCallback(this)
        context.unregisterReceiver(onScreenOff)
        display?.release()
        display = null
        projection.stop()
        capture.post {
            watch.close()
            frames.close(onDone = thread::quitSafely)
        }
    }
}

private class HandlerClock(private val handler: Handler) : ScreenClock {
    private var pending: Runnable? = null
    override val now get() = SystemClock.uptimeMillis()

    override fun wakeAt(time: Long, onWake: () -> Unit) {
        cancel()
        pending = Runnable(onWake).also { handler.postAtTime(it, time) }
    }

    override fun cancel() {
        pending?.let(handler::removeCallbacks)
        pending = null
    }
}
