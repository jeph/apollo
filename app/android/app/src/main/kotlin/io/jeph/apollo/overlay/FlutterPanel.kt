package io.jeph.apollo.overlay

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.text.InputType
import android.view.HapticFeedbackConstants
import android.view.SoundEffectConstants
import android.view.View
import android.view.WindowManager.LayoutParams
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class FlutterPanel(
    private val app: ApolloApplication,
    val engine: FlutterEngine,
    context: Context,
    requestStorage: (MethodChannel.Result) -> Unit,
    private val opensWithKeyboard: Boolean = false,
    private val dismiss: () -> Unit
) {
    val surface: FlutterView = object :
        FlutterView(context, FlutterTextureView(context).apply { isOpaque = false }) {
        // Android only opens a window with the keyboard up if its focused view says it takes text.
        override fun onCheckIsTextEditor() = opensWithKeyboard

        // Until Flutter has a text field, the keyboard would take another height for no text.
        override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection? {
            val connection = super.onCreateInputConnection(outAttrs)
            if (connection != null || !opensWithKeyboard) return connection
            outAttrs.inputType = InputType.TYPE_CLASS_TEXT or
                InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or
                InputType.TYPE_TEXT_FLAG_AUTO_CORRECT or
                InputType.TYPE_TEXT_FLAG_MULTI_LINE
            outAttrs.imeOptions = EditorInfo.IME_ACTION_NONE or EditorInfo.IME_FLAG_NO_FULLSCREEN
            return BaseInputConnection(this, false)
        }
    }
    private val clipboard by lazy {
        requireNotNull(context.getSystemService(ClipboardManager::class.java))
    }
    private val attachments =
        app.attachments.attach(engine.dartExecutor.binaryMessenger, requestStorage)

    init {
        surface.isScrollContainer = true
        surface.hideFocusHighlight()
        engine.platformChannel.channel.setMethodCallHandler(::platform)
    }

    fun attach() {
        surface.attachToFlutterEngine(engine)
        surface.requestFocus()
    }

    fun resume() {
        if (!engine.dartExecutor.isExecutingDart) {
            engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        }
        engine.lifecycleChannel.appIsResumed()
    }

    fun focusChanged(focused: Boolean) {
        val lifecycle = engine.lifecycleChannel
        if (focused) lifecycle.aWindowIsFocused() else lifecycle.noWindowsAreFocused()
    }

    fun detach() {
        engine.lifecycleChannel.appIsPaused()
        surface.detachFromFlutterEngine()
    }

    fun dispose() {
        attachments.setMethodCallHandler(null)
        engine.platformChannel.channel.setMethodCallHandler(null)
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

            "SystemNavigator.pop" -> dismiss()

            "SystemSound.play" -> surface.playSoundEffect(SoundEffectConstants.CLICK)

            "HapticFeedback.vibrate" -> {
                surface.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
            }

            else -> {
                // The underlying app owns system bar styling while the panel is open.
                if (!call.method.startsWith("SystemChrome.")) return reply.notImplemented()
            }
        }
        reply.success(response)
    }
}

// Android would tint the whole window grey after a key press.
internal fun View.hideFocusHighlight() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) defaultFocusHighlightEnabled = false
}

internal fun Context.openLink(uri: Uri): Boolean = try {
    startActivity(Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    true
} catch (_: ActivityNotFoundException) {
    false
}

internal fun LayoutParams.coverCutout() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        layoutInDisplayCutoutMode = LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        layoutInDisplayCutoutMode = LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
    }
}
