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
        projected?.watch?.look(onLook) ?: onLook(null)
    }

    override fun close() {
        projected?.close()
        projected = null
    }
}

private class Projected(
    private val context: Context,
    private val projection: MediaProjection,
    own: OwnWindows,
    private val isTakingScreenshot: () -> Boolean,
    private val onEvent: (ScreenEvent) -> Unit
) : MediaProjection.Callback() {
    private val main = Handler(Looper.getMainLooper())
    private val keyguard = requireNotNull(context.getSystemService(KeyguardManager::class.java))
    private val frames = ScreenFrames(context, own, { watch.frameArrived() }, ::resize)
    val watch: ScreenWatch = ScreenWatch(frames, HandlerClock(main), onEvent)
    private var display: VirtualDisplay? = null
    private val density get() = context.resources.configuration.densityDpi
    private val onScreenOff = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) =
            onEvent(ScreenEvent.Ended(ScreenEnd.LOCKED))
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

    private fun resize(width: Int, height: Int) {
        if (width == frames.content.width() && height == frames.content.height()) return
        // Resizing makes Android fit the content into the surface, so that has to be the new one.
        display?.surface = frames.open(width, height)
        display?.resize(frames.size.width, frames.size.height, density)
        watch.startOver()
    }

    override fun onCapturedContentResize(width: Int, height: Int) = resize(width, height)

    override fun onCapturedContentVisibilityChanged(isVisible: Boolean) =
        watch.setHidden(!isVisible)

    override fun onStop() {
        val end = when {
            keyguard.isKeyguardLocked -> ScreenEnd.LOCKED
            isTakingScreenshot() -> ScreenEnd.SCREENSHOT
            else -> ScreenEnd.STOPPED
        }
        onEvent(ScreenEvent.Ended(end))
    }

    fun close() {
        watch.close()
        projection.unregisterCallback(this)
        context.unregisterReceiver(onScreenOff)
        display?.release()
        projection.stop()
        frames.close()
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
