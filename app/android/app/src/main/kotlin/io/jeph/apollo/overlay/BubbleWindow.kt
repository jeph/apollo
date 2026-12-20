package io.jeph.apollo.overlay

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.PixelFormat
import android.net.Uri
import android.os.Build
import android.util.Log
import android.view.HapticFeedbackConstants
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.SoundEffectConstants
import android.view.View
import android.view.WindowManager
import android.view.WindowManager.LayoutParams as WindowParams
import android.widget.FrameLayout
import android.window.OnBackInvokedDispatcher
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.dart.DartExecutor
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
            layoutInDisplayCutoutMode = WindowParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            layoutInDisplayCutoutMode = WindowParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
    }
    private val engine = app.engine()
    private val clipboard by lazy {
        requireNotNull(context.getSystemService(ClipboardManager::class.java))
    }
    private val systemDialogs = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            host.dismiss()
        }
    }
    val container: FrameLayout = object : FrameLayout(context) {
        private var touchBeganInGestureZone = false

        override fun onAttachedToWindow() {
            super.onAttachedToWindow()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                findOnBackInvokedDispatcher()?.registerOnBackInvokedCallback(
                    OnBackInvokedDispatcher.PRIORITY_DEFAULT,
                    ::back
                )
            }
        }

        // Android delivers the close broadcast to apps about half a second after Home and
        // Recents swipes begin, but cancels the touch it takes over as soon as they do.
        override fun dispatchTouchEvent(event: MotionEvent): Boolean {
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    touchBeganInGestureZone = event.y >= height - bottomGestureInset()
                }

                MotionEvent.ACTION_CANCEL -> if (touchBeganInGestureZone) host.dismiss()
            }
            return super.dispatchTouchEvent(event)
        }

        private fun bottomGestureInset(): Int {
            val insets = ViewCompat.getRootWindowInsets(this) ?: return 0
            return insets.getInsets(WindowInsetsCompat.Type.mandatorySystemGestures()).bottom
        }

        override fun dispatchKeyEvent(event: KeyEvent): Boolean {
            if (event.keyCode != KeyEvent.KEYCODE_BACK) return super.dispatchKeyEvent(event)
            if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) back()
            return true
        }

        override fun onWindowFocusChanged(hasWindowFocus: Boolean) {
            super.onWindowFocusChanged(hasWindowFocus)
            val lifecycle = engine.lifecycleChannel
            if (hasWindowFocus) lifecycle.aWindowIsFocused() else lifecycle.noWindowsAreFocused()
        }
    }
    val surface = FlutterView(context, FlutterTextureView(context).apply { isOpaque = false })
    private val host: OverlayHost
    private val attachments: MethodChannel
    var pendingAction: BubbleAction? = null
        private set
    val busy get() = pendingAction != null
    val visible get() = host.expanded &&
        container.isShown &&
        container.windowVisibility == View.VISIBLE

    init {
        app.detachChat?.invoke()
        attachments = app.attachments.attach(engine.dartExecutor.binaryMessenger) {
            startAction(STORAGE, it)
        }
        surface.isScrollContainer = true
        container.addView(surface)
        host = OverlayHost(
            context,
            app.overlayPreferences,
            engine.dartExecutor.binaryMessenger,
            this
        )
        engine.platformChannel.channel.setMethodCallHandler(::platform)
    }

    fun show() {
        if (container.parent != null || !windows.addPanel(container, params)) return
        ContextCompat.registerReceiver(
            context,
            systemDialogs,
            IntentFilter(SYSTEM_DIALOGS_CLOSED),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
        surface.attachToFlutterEngine(engine)
        surface.requestFocus()
        host.start()
        if (!engine.dartExecutor.isExecutingDart) {
            engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        }
        engine.lifecycleChannel.appIsResumed()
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
        engine.lifecycleChannel.appIsPaused()
        surface.detachFromFlutterEngine()
        windows.removeViewImmediate(container)
    }

    fun dispose() {
        host.dispose()
        attachments.setMethodCallHandler(null)
        hide()
        engine.platformChannel.channel.setMethodCallHandler(null)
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
        val intent = Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            context.startActivity(intent)
        } catch (_: ActivityNotFoundException) {
            return false
        }
        collapse()
        return true
    }

    private fun platform(call: MethodCall, reply: MethodChannel.Result) {
        var response: Map<String, Any>? = null
        when (call.method) {
            "Clipboard.getData" -> {
                val text = clipboard.primaryClip?.getItemAt(0)?.text
                response = text?.let { mapOf("text" to it.toString()) }
            }

            "Clipboard.hasStrings" -> {
                val text = clipboard.primaryClipDescription?.hasMimeType("text/*") == true
                response = mapOf("value" to text)
            }

            "Clipboard.setData" -> clipboard.setPrimaryClip(
                ClipData.newPlainText("text", call.argument<String>("text"))
            )

            "SystemNavigator.setFrameworkHandlesBack" -> {
                app.frameworkHandlesBack = call.arguments == true
            }

            "SystemNavigator.pop" -> host.dismiss()

            "SystemSound.play" -> container.playSoundEffect(SoundEffectConstants.CLICK)

            "HapticFeedback.vibrate" -> {
                container.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
            }

            else -> {
                // The underlying app owns system bar styling while the panel is open.
                if (!call.method.startsWith("SystemChrome.")) return reply.notImplemented()
            }
        }
        reply.success(response)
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
