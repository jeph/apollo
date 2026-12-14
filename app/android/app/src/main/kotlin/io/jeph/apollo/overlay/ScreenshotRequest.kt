package io.jeph.apollo.overlay

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.graphics.Rect
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.view.View
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.Lifecycle
import io.flutter.plugin.common.MethodChannel

internal class ScreenshotRequest(private val activity: FragmentActivity) {
    private val content get() = activity.findViewById<View>(android.R.id.content)
    private val handler = Handler(Looper.getMainLooper())
    private var response: MethodChannel.Result? = null
    private var consent: Intent? = null
    private var connection: CaptureConnection? = null
    private var asking = false
    val pending get() = response != null

    private val permission = activity.registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { result ->
        if (!asking) return@registerForActivityResult
        asking = false
        if (result.resultCode != Activity.RESULT_OK || result.data == null) {
            cancel()
            return@registerForActivityResult
        }
        consent = result.data
        armTimeout()
        if (activity.hasWindowFocus()) onFocus()
    }

    fun request(reply: MethodChannel.Result) {
        if (pending || !activity.hasWindowFocus()) {
            reply.success(null)
            return
        }
        response = reply
        WindowCompat.getInsetsController(activity.window, content)
            .hide(WindowInsetsCompat.Type.ime())
        content.alpha = 0f
        armTimeout()
        activity.window.decorView.afterFrame {
            if (response !== reply) return@afterFrame
            val manager = activity.getSystemService(MediaProjectionManager::class.java)
            if (manager == null) {
                finish(failed = true)
                return@afterFrame
            }
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val config = MediaProjectionConfig.createConfigForDefaultDisplay()
                manager.createScreenCaptureIntent(config)
            } else {
                manager.createScreenCaptureIntent()
            }
            asking = true
            handler.removeCallbacksAndMessages(null)
            try {
                permission.launch(intent)
            } catch (_: ActivityNotFoundException) {
                finish(failed = true)
            } catch (_: SecurityException) {
                finish(failed = true)
            }
        }
    }

    fun onFocus() {
        val grant = consent ?: return
        if (activity.lifecycle.currentState != Lifecycle.State.RESUMED) return
        consent = null
        val capture = CaptureConnection(grant)
        connection = capture
        WindowCompat.getInsetsController(activity.window, content)
            .hide(WindowInsetsCompat.Type.ime())
        // SystemUI restores focus before its dim layer finishes fading out.
        val scale = Settings.Global.getFloat(
            activity.contentResolver,
            Settings.Global.TRANSITION_ANIMATION_SCALE,
            1f
        )
        val delay = (400 * scale.coerceIn(1f, 10f)).toLong()
        handler.postDelayed({
            if (connection === capture) capture.bind()
        }, delay)
    }

    fun onPause() {
        if (pending && !asking) cancel()
    }

    fun cancel() = finish()

    private fun armTimeout() {
        handler.postDelayed({ finish(failed = true) }, BUBBLE_ACTION_TIMEOUT_MS)
    }

    private fun finish(bytes: ByteArray? = null, failed: Boolean = false) {
        val reply = response ?: return
        response = null
        asking = false
        consent = null
        handler.removeCallbacksAndMessages(null)
        connection?.close()
        connection = null
        content.alpha = 1f
        if (failed) {
            reply.error("capture_failed", "Screenshot unavailable", null)
        } else {
            reply.success(bytes)
        }
    }

    private inner class CaptureConnection(private val grant: Intent) : ServiceConnection {
        private var bound = false
        private var session: ScreenshotService.Capture? = null

        fun bind() {
            if (!activity.hasWindowFocus()) return cancel()
            val insets = androidx.core.view.ViewCompat.getRootWindowInsets(content)
            if (insets?.isVisible(WindowInsetsCompat.Type.ime()) == true) {
                finish(failed = true)
                return
            }
            val intent = Intent(activity, ScreenshotService::class.java)
            bound = activity.bindService(intent, this, Context.BIND_AUTO_CREATE)
            if (!bound) finish(failed = true)
        }

        override fun onServiceConnected(name: ComponentName, binder: IBinder) {
            if (connection !== this) return
            if (!activity.hasWindowFocus()) return cancel()
            val capture = binder as ScreenshotService.Capture
            session = capture
            val bounds = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                activity.windowManager.maximumWindowMetrics.bounds
            } else {
                Rect(0, 0, activity.window.decorView.width, activity.window.decorView.height)
            }
            capture.start(grant, bounds) { bytes ->
                if (connection === this) finish(bytes, failed = bytes == null)
            }
        }

        override fun onServiceDisconnected(name: ComponentName) {
            if (connection === this) finish(failed = true)
        }

        fun close() {
            session?.stop()
            if (bound) activity.unbindService(this)
        }
    }
}
