package io.jeph.apollo.overlay

import android.animation.ValueAnimator
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.view.View
import android.view.ViewGroup
import android.view.ViewGroup.LayoutParams
import android.view.animation.PathInterpolator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class OverlayHost(
    private val activity: Activity,
    private val preferences: OverlayPreferences,
    private val channel: MethodChannel,
) {
    private var strip: BubbleStrip? = null
    private var transition: ValueAnimator? = null
    private var closing = false
    private var openingSettings = false
    private var pickingFile = false
    private val permitted get() = Settings.canDrawOverlays(activity)
    private val surface get() = activity.findViewById<View>(FlutterActivity.FLUTTER_VIEW_ID)

    init {
        channel.setMethodCallHandler(::handle)
        preferences.onDisabled = {
            val background = preferences.expanded && activity.moveTaskToBack(true)
            hide(background)
            channel.invokeMethod("disabled", null)
        }
    }

    fun launch(intent: Intent) {
        if (intent.action != SHOW_BUBBLES || !preferences.enabled || !permitted) {
            hide()
            return
        }
        if (preferences.expanded) {
            channel.invokeMethod("select", "")
            return
        }
        surface.alpha = 0f
        preferences.expanded = true
        channel.invokeMethod("visibility", true)
    }

    fun start() {
        preferences.activityVisible = true
    }

    fun resume() {
        preferences.activityVisible = true
        if (!preferences.expanded) surface.alpha = 1f
        if (openingSettings) {
            openingSettings = false
            if (permitted) preferences.enabled = true
        }
        if (!preferences.enabled) return
        if (!permitted) {
            disable()
            return
        }
        if (preferences.refreshBubble == null) BubbleService.start(activity)
    }

    private fun hide(background: Boolean = false) {
        if (!preferences.expanded) return
        preferences.expanded = false
        transition?.cancel()
        transition = null
        closing = false
        strip?.let { (it.parent as? ViewGroup)?.removeView(it) }
        strip = null
        surface.apply {
            alpha = if (background) 0f else 1f
            scaleX = 1f
            scaleY = 1f
        }
        channel.invokeMethod("visibility", false)
        if (background) preferences.activityVisible = false
    }

    fun stop() {
        if (!pickingFile) hide()
        preferences.activityVisible = false
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pickingFile = false
        preferences.onDisabled = null
        stop()
    }

    private fun disable() {
        openingSettings = false
        preferences.disable()
        BubbleService.stop(activity)
    }

    private fun enable() {
        if (permitted) {
            preferences.enabled = true
            BubbleService.start(activity)
            return
        }
        val intent = Intent(
            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
            Uri.parse("package:${activity.packageName}"),
        )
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
            "dismiss" -> dismiss()
            "render" -> render(call)
            else -> return result.notImplemented()
        }
        result.success(mapOf(
            "enabled" to (preferences.enabled && permitted),
            "expanded" to preferences.expanded,
        ))
    }

    private fun render(call: MethodCall) {
        if (!preferences.enabled) return
        val unread = call.argument<Int>("unread") ?: 0
        val threads = call.argument<List<Map<String, String>>>("threads").orEmpty().map {
            val title = it.getValue("title").trim().ifEmpty { "Conversation" }
            BubbleThread(it.getValue("id"), title)
        }
        val changed = preferences.threads != threads
        if (changed) preferences.threads = threads
        val countChanged = unread != preferences.count
        if (countChanged) preferences.count = unread
        if ((countChanged || changed) && !preferences.activityVisible) {
            preferences.refreshBubble?.invoke()
        }
        if (!preferences.expanded || closing) return
        val top = call.argument<Int>("panelTop")
        strip?.visibility = if (top == null) View.INVISIBLE else View.VISIBLE
        if (top == null) return
        val row = strip ?: attachStrip()
        row.render(threads, call.argument("selected"), unread, call.argument<Boolean>("dark") == true)
        row.position(
            requireNotNull(call.argument<Int>("panelLeft")),
            top,
            requireNotNull(call.argument<Int>("panelWidth")),
        )
    }

    private fun attachStrip(): BubbleStrip {
        val row = BubbleStrip(
            activity,
            onSelect = { channel.invokeMethod("select", it) },
            onClose = { id ->
                if (id.isEmpty()) {
                    disable()
                } else {
                    channel.invokeMethod("close", id)
                }
            },
            onDrag = { surface.alpha = if (it) 0f else 1f },
        )
        activity.addContentView(row, LayoutParams(
            LayoutParams.MATCH_PARENT,
            LayoutParams.MATCH_PARENT,
        ))
        strip = row
        row.alpha = 0f
        row.post {
            if (strip !== row || closing) return@post
            val location = IntArray(2)
            val panel = surface
            panel.getLocationOnScreen(location)
            row.pivotX = preferences.anchor.x - location[0]
            row.pivotY = preferences.anchor.y - location[1]
            panel.pivotX = row.pivotX
            panel.pivotY = row.pivotY
            animate(row, opening = true)
        }
        return row
    }

    private fun dismiss() {
        if (!preferences.expanded || closing) return
        closing = true
        val row = strip
        if (row == null) finishClosing() else animate(row, opening = false)
    }

    private fun finishClosing() {
        hide(background = activity.moveTaskToBack(true))
    }

    private fun animate(row: BubbleStrip, opening: Boolean) {
        transition?.cancel()
        val panel = surface
        val from = if (opening) 0f else row.alpha
        val to = if (opening) 1f else 0f
        val animator = ValueAnimator.ofFloat(from, to).apply {
            duration = if (opening) 220 else 170
            interpolator = if (opening) {
                PathInterpolator(0.2f, 0f, 0.2f, 1f)
            } else {
                PathInterpolator(0.4f, 0f, 0.8f, 1f)
            }
            addUpdateListener {
                val t = it.animatedValue as Float
                val scale = 1f + 0.035f * (1f - t)
                panel.alpha = t
                row.alpha = t
                panel.scaleX = scale
                panel.scaleY = scale
                row.scaleX = scale
                row.scaleY = scale
                if (!opening && it.animatedFraction == 1f) finishClosing()
            }
        }
        transition = animator
        animator.start()
    }
}
