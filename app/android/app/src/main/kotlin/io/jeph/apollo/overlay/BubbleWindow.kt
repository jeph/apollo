package io.jeph.apollo.overlay

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.PixelFormat
import android.net.Uri
import android.os.Build
import android.util.Log
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.view.WindowManager.LayoutParams as WindowParams
import android.widget.FrameLayout
import android.window.OnBackInvokedDispatcher
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class BubbleWindow(
    private val app: ApolloApplication,
    private val context: Context,
    type: Int
) {
    private val windows = requireNotNull(context.getSystemService(WindowManager::class.java))
    private val params = WindowParams(
        type,
        WindowParams.FLAG_HARDWARE_ACCELERATED or WindowParams.FLAG_LAYOUT_IN_SCREEN,
        PixelFormat.TRANSLUCENT
    ).apply {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            setFitInsetsTypes(0)
        }
        coverCutout()
    }
    private val flutter = FlutterPanel(
        app,
        app.claimEngine(),
        context,
        requestStorage = { startAction(STORAGE, it) },
        dismiss = { host.dismiss() }
    )
    private val engine = flutter.engine
    private val systemDialogs = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            host.dismiss()
        }
    }
    val container: FrameLayout = object : HomeSwipeLayout(context) {
        override fun onHomeSwipe() = host.dismiss()

        override fun onAttachedToWindow() {
            super.onAttachedToWindow()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                findOnBackInvokedDispatcher()?.registerOnBackInvokedCallback(
                    OnBackInvokedDispatcher.PRIORITY_DEFAULT,
                    ::back
                )
            }
        }

        override fun dispatchKeyEvent(event: KeyEvent): Boolean {
            if (event.keyCode != KeyEvent.KEYCODE_BACK) return super.dispatchKeyEvent(event)
            if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) back()
            return true
        }

        override fun onWindowFocusChanged(hasWindowFocus: Boolean) {
            super.onWindowFocusChanged(hasWindowFocus)
            flutter.focusChanged(hasWindowFocus)
        }
    }
    val surface = flutter.surface
    private val host: OverlayHost
    var pendingAction: BubbleAction? = null
        private set
    val busy get() = pendingAction != null
    val visible get() = host.expanded &&
        container.isShown &&
        container.windowVisibility == View.VISIBLE

    init {
        container.addView(surface)
        host = OverlayHost(
            context,
            app.overlayPreferences,
            engine.dartExecutor.binaryMessenger,
            this
        )
    }

    fun show() {
        if (container.parent != null || !windows.addPanel(container, params)) return
        ContextCompat.registerReceiver(
            context,
            systemDialogs,
            IntentFilter(SYSTEM_DIALOGS_CLOSED),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
        flutter.attach()
        host.start()
        flutter.resume()
    }

    private fun back() {
        if (!busy) engine.navigationChannel.popRoute()
    }

    private fun collapse() {
        host.stop()
        hide()
    }

    fun hide() {
        if (container.parent == null) return
        context.unregisterReceiver(systemDialogs)
        pendingAction?.close()
        flutter.detach()
        windows.removeViewImmediate(container)
    }

    fun dispose() {
        host.dispose()
        hide()
        flutter.dispose()
        app.bubbleWindow = null
    }

    fun action(call: MethodCall, reply: MethodChannel.Result) {
        if (call.arguments == false) {
            if (pendingAction?.method == call.method) pendingAction?.close()
            reply.success(null)
            return
        }
        startAction(call.method, reply)
    }

    private fun startAction(method: String, reply: MethodChannel.Result) {
        if (busy || !container.hasWindowFocus()) {
            reply.error("busy", "Bubble is unavailable", null)
            return
        }
        val request = BubbleAction(method, reply, engine) {
            pendingAction = null
            container.visibility = View.VISIBLE
        }
        pendingAction = request
        val recording = method == MICROPHONE &&
            context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        request.start(context, recording)
        if (!recording) container.visibility = View.INVISIBLE
    }

    fun launch(uri: Uri): Boolean {
        val opened = context.openLink(uri)
        if (opened) collapse()
        return opened
    }
}

// Android 12 restricts sending this broadcast. Overlays still receive it for Home and Recents.
private const val SYSTEM_DIALOGS_CLOSED = "android.intent.action.CLOSE_SYSTEM_DIALOGS"

private fun WindowManager.addPanel(panel: FrameLayout, params: WindowParams): Boolean = try {
    addView(panel, params)
    true
} catch (error: WindowManager.BadTokenException) {
    Log.w("BubbleWindow", "Android rejected the panel window", error)
    false
} catch (error: WindowManager.InvalidDisplayException) {
    Log.w("BubbleWindow", "Android removed the overlay display", error)
    false
} catch (error: SecurityException) {
    Log.w("BubbleWindow", "Android denied overlay access", error)
    false
}
