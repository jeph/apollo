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
import android.view.SoundEffectConstants
import android.view.WindowManager
import android.view.WindowManager.LayoutParams as WindowParams
import android.widget.FrameLayout
import android.window.OnBackInvokedDispatcher
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class BubbleWindow(
    private val app: ApolloApplication,
    context: Context,
    type: Int,
) : FrameLayout(context) {
    private val windows = requireNotNull(context.getSystemService(WindowManager::class.java))
    private val params = WindowParams(
        type,
        WindowParams.FLAG_HARDWARE_ACCELERATED or WindowParams.FLAG_LAYOUT_IN_SCREEN,
        PixelFormat.TRANSLUCENT,
    ).apply {
        softInputMode = WindowParams.SOFT_INPUT_ADJUST_RESIZE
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
            if (!busy) collapse()
        }
    }
    val surface = FlutterView(context, FlutterTextureView(context).apply { isOpaque = false })
    private val host: OverlayHost
    var pendingAction: BubbleAction? = null
        private set
    val busy get() = pendingAction != null

    init {
        app.detachChat?.invoke()
        addView(surface)
        host = OverlayHost(
            context,
            app.overlayPreferences,
            engine.dartExecutor.binaryMessenger,
            this,
        )
        engine.platformChannel.channel.setMethodCallHandler(::platform)
    }

    fun show() {
        if (parent != null) return
        try {
            windows.addView(this, params)
        } catch (error: WindowManager.BadTokenException) {
            Log.w("BubbleWindow", "Android rejected the panel window", error)
            return
        } catch (error: SecurityException) {
            Log.w("BubbleWindow", "Android denied overlay access", error)
            return
        }
        ContextCompat.registerReceiver(
            context,
            systemDialogs,
            IntentFilter(Intent.ACTION_CLOSE_SYSTEM_DIALOGS),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        surface.attachToFlutterEngine(engine)
        surface.requestFocus()
        host.start()
        if (!engine.dartExecutor.isExecutingDart) {
            engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        }
        engine.lifecycleChannel.appIsResumed()
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            findOnBackInvokedDispatcher()?.registerOnBackInvokedCallback(
                OnBackInvokedDispatcher.PRIORITY_DEFAULT,
                ::back,
            )
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.keyCode != KeyEvent.KEYCODE_BACK) return super.dispatchKeyEvent(event)
        if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) back()
        return true
    }

    private fun back() {
        if (!busy) engine.navigationChannel.popRoute()
    }

    override fun onWindowFocusChanged(hasWindowFocus: Boolean) {
        super.onWindowFocusChanged(hasWindowFocus)
        val lifecycle = engine.lifecycleChannel
        if (hasWindowFocus) lifecycle.aWindowIsFocused() else lifecycle.noWindowsAreFocused()
    }

    private fun collapse() {
        host.stop()
        hide()
    }

    fun hide() {
        if (parent == null) return
        context.unregisterReceiver(systemDialogs)
        pendingAction?.close()
        engine.lifecycleChannel.appIsPaused()
        surface.detachFromFlutterEngine()
        windows.removeViewImmediate(this)
    }

    fun dispose() {
        host.dispose()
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
        if (busy || !hasWindowFocus()) {
            reply.error("busy", "Bubble is unavailable", null)
            return
        }
        val request = BubbleAction(call.method, reply, engine) {
            pendingAction = null
            visibility = VISIBLE
        }
        pendingAction = request
        val recording = call.method == MICROPHONE &&
            context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        request.start(context, recording)
        if (!recording) visibility = INVISIBLE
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
        when (call.method) {
            "Clipboard.getData" -> {
                val text = clipboard.primaryClip?.getItemAt(0)?.text
                reply.success(text?.let { mapOf("text" to it.toString()) })
                return
            }
            "Clipboard.hasStrings" -> {
                val text = clipboard.primaryClipDescription?.hasMimeType("text/*") == true
                reply.success(mapOf("value" to text))
                return
            }
            "Clipboard.setData" -> clipboard.setPrimaryClip(
                ClipData.newPlainText("text", call.argument<String>("text")),
            )
            "SystemNavigator.setFrameworkHandlesBack" -> {
                app.frameworkHandlesBack = call.arguments == true
            }
            "SystemNavigator.pop" -> host.dismiss()
            "SystemSound.play" -> playSoundEffect(SoundEffectConstants.CLICK)
            "HapticFeedback.vibrate" -> performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
            else -> {
                // The underlying app owns system bar styling while the panel is open.
                if (!call.method.startsWith("SystemChrome.")) return reply.notImplemented()
            }
        }
        reply.success(null)
    }
}
