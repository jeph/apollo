package io.jeph.apollo.overlay

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.WindowManager.LayoutParams
import androidx.fragment.app.FragmentActivity
import io.flutter.embedding.android.ExclusiveAppComponent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.attachments.StoragePermission

internal const val MICROPHONE = "microphone"
internal const val SCREENSHOT = "screenshot"
internal const val STORAGE = "storage"
internal const val FILE_PICKER = "filePicker"
internal const val BUBBLE_ACTION_TIMEOUT_MS = 5_000L

internal class BubbleAction(
    val method: String,
    private var reply: MethodChannel.Result?,
    val engine: FlutterEngine,
    private val finished: () -> Unit
) {
    val usesFlutter get() = method != SCREENSHOT && method != STORAGE
    private var activity: BubbleActionActivity? = null
    private var closed = false
    private val timeout = Runnable { close() }
    private val handler = Handler(Looper.getMainLooper())

    fun start(context: Context, recording: Boolean) {
        handler.postDelayed(timeout, BUBBLE_ACTION_TIMEOUT_MS)
        context.startActivity(
            Intent(context, BubbleActionActivity::class.java)
                .putExtra("recording", recording)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)
        )
    }

    fun attach(host: BubbleActionActivity) {
        handler.removeCallbacks(timeout)
        activity = host
        val response = requireNotNull(reply)
        reply = null
        if (usesFlutter) {
            engine.activityControlSurface.attachToActivity(host, host.lifecycle)
            response.success(null)
            return
        }
        val callback = object : MethodChannel.Result by response {
            override fun success(result: Any?) {
                close()
                response.success(result)
            }

            override fun error(code: String, message: String?, details: Any?) {
                close()
                response.error(code, message, details)
            }
        }
        if (method == STORAGE) host.storage.request(callback) else host.screenshot.request(callback)
    }

    fun close() {
        if (closed) return
        closed = true
        handler.removeCallbacks(timeout)
        val host = activity
        activity = null
        if (host != null) {
            host.detachFromFlutterEngine()
            when (method) {
                STORAGE -> host.storage.cancel()
                SCREENSHOT -> host.screenshot.cancel()
                else -> engine.activityControlSurface.detachFromActivity()
            }
        }
        reply?.error("unavailable", "Android could not open the requested action", null)
        reply = null
        finished()
    }
}

class BubbleActionActivity :
    FragmentActivity(),
    ExclusiveAppComponent<Activity> {
    internal val screenshot = ScreenshotRequest(this)
    internal val storage = StoragePermission(this)
    private var action: BubbleAction? = null
    private var attached = false
    private val recording get() = intent.getBooleanExtra("recording", false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = application as ApolloApplication
        action = app.bubbleWindow?.pendingAction ?: app.assistant.sheet?.picker?.action
        if (action == null) {
            finishAndRemoveTask()
            return
        }
        if (recording) {
            window.addFlags(LayoutParams.FLAG_NOT_FOCUSABLE or LayoutParams.FLAG_NOT_TOUCHABLE)
        }
    }

    override fun getAppComponent(): Activity = this

    override fun detachFromFlutterEngine() {
        action = null
        finishAndRemoveTask()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) ready()
    }

    override fun onPostResume() {
        super.onPostResume()
        if (recording || hasWindowFocus()) ready()
    }

    private fun ready() {
        if (!attached) {
            attached = true
            action?.attach(this)
        }
        screenshot.onFocus()
    }

    override fun onPause() {
        screenshot.onPause()
        super.onPause()
    }

    override fun onStop() {
        screenshot.cancel()
        super.onStop()
    }

    override fun onDestroy() {
        action?.close()
        super.onDestroy()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val request = action ?: return
        if (!request.usesFlutter) return
        request.engine.activityControlSurface.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val request = action ?: return
        if (!request.usesFlutter) return
        request.engine.activityControlSurface.onRequestPermissionsResult(
            requestCode,
            permissions,
            grantResults
        )
    }
}
