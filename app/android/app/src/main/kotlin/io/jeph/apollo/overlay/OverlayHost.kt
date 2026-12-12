package io.jeph.apollo.overlay

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.view.View
import android.view.ViewGroup
import android.view.ViewGroup.LayoutParams
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class OverlayHost(
    private val activity: Activity,
    private val preferences: OverlayPreferences,
    private val channel: MethodChannel,
) {
    private var strip: BubbleStrip? = null
    private var resumed = false
    private var openingSettings = false
    private var pickingFile = false
    private var returnToApp = false
    private val permitted get() = Settings.canDrawOverlays(activity)
    private val surface get() = activity.findViewById<View>(FlutterActivity.FLUTTER_VIEW_ID)

    init {
        channel.setMethodCallHandler(::handle)
    }

    fun launch(intent: Intent) {
        if (intent.action != SHOW_BUBBLES || !preferences.enabled || !permitted) {
            hide()
            return
        }
        if (preferences.expanded) return
        returnToApp = resumed
        surface.alpha = 0f
        preferences.expanded = true
        BubbleService.start(activity)
        channel.invokeMethod("visibility", true)
    }

    fun resume() {
        resumed = true
        if (openingSettings) {
            openingSettings = false
            if (permitted) preferences.enabled = true
        }
        if (!preferences.enabled) return
        if (!permitted) {
            disable()
            return
        }
        BubbleService.start(activity)
    }

    private fun hide() {
        if (!preferences.expanded) return
        preferences.expanded = false
        strip?.let { (it.parent as? ViewGroup)?.removeView(it) }
        strip = null
        surface.alpha = 1f
        channel.invokeMethod("visibility", false)
        if (preferences.enabled && permitted) BubbleService.start(activity)
    }

    fun stop() {
        resumed = false
        if (!pickingFile) hide()
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pickingFile = false
        stop()
    }

    private fun disable() {
        openingSettings = false
        preferences.enabled = false
        preferences.count = 0
        hide()
        BubbleService.stop(activity)
    }

    private fun enable() {
        if (permitted) {
            preferences.enabled = true
            BubbleService.start(activity)
            return
        }
        val intent = Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${activity.packageName}"))
        activity.startActivity(intent)
        openingSettings = true
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "state" -> Unit
            "filePicker" -> {
                pickingFile = call.arguments == true
                result.success(null)
                return
            }
            "enable" -> try {
                enable()
            } catch (_: ActivityNotFoundException) {
                result.error("unavailable", "Overlay permission settings are unavailable", null)
                return
            }
            "disable" -> disable()
            "dismiss" -> {
                if (preferences.expanded && !returnToApp) activity.moveTaskToBack(true)
                hide()
            }
            "render" -> render(call)
            else -> return result.notImplemented()
        }
        result.success(mapOf("enabled" to (preferences.enabled && permitted), "expanded" to preferences.expanded))
    }

    private fun render(call: MethodCall) {
        if (!preferences.enabled) return
        val unread = call.argument<Int>("unread") ?: 0
        if (unread != preferences.count) {
            preferences.count = unread
            if (resumed && !preferences.expanded) BubbleService.start(activity)
        }
        if (!preferences.expanded) return
        val top = call.argument<Int>("panelTop")
        strip?.visibility = if (top == null) View.INVISIBLE else View.VISIBLE
        if (top == null) return
        val threads = call.argument<List<Map<String, String>>>("threads").orEmpty().map {
            BubbleThread(it.getValue("id"), it.getValue("title"))
        }
        val row = strip ?: attachStrip()
        row.render(threads, call.argument("selected"), unread, call.argument<Boolean>("dark") == true)
        row.position(top)
    }

    private fun attachStrip(): BubbleStrip {
        surface.alpha = 1f
        val row = BubbleStrip(
            activity,
            onSelect = { channel.invokeMethod("select", it) },
            onClose = { channel.invokeMethod("close", it) },
            onDrag = { surface.alpha = if (it) 0f else 1f },
        )
        activity.addContentView(row, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))
        strip = row
        return row
    }
}
