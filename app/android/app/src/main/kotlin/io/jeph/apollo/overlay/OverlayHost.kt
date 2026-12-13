package io.jeph.apollo.overlay

import android.animation.ValueAnimator
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.graphics.Rect
import android.net.Uri
import android.provider.Settings
import android.view.View
import android.view.ViewGroup
import android.view.ViewGroup.LayoutParams
import android.view.animation.PathInterpolator
import androidx.core.view.doOnLayout
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class OverlayHost(
    private val activity: Activity,
    private val preferences: OverlayPreferences,
    private val channel: MethodChannel,
) {
    private var strip: BubbleStrip? = null
    private val scrim = View(activity)
    private val bounds = Rect()
    private val anchor
        get() = if (preferences.expanded) {
            mapOf("right" to preferences.rightEdge, "fraction" to preferences.heightFraction)
        } else {
            null
        }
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
        channel.invokeMethod("visibility", anchor)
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
        (scrim.parent as? ViewGroup)?.removeView(scrim)
        surface.apply {
            clipBounds = null
            translationX = 0f
            translationY = 0f
            alpha = if (background) 0f else 1f
            scaleX = 1f
            scaleY = 1f
        }
        channel.invokeMethod("visibility", null)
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
            "anchor" to anchor,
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
        val left = requireNotNull(call.argument<Int>("panelLeft"))
        val width = requireNotNull(call.argument<Int>("panelWidth"))
        val height = requireNotNull(call.argument<Int>("panelHeight"))
        bounds.set(left, top, left + width, top + height)
        scrim.setBackgroundColor(requireNotNull(call.argument<Number>("scrim")).toInt())
        row.position(left, top, width)
    }

    private fun attachStrip(): BubbleStrip {
        val row = BubbleStrip(
            activity,
            rightEdge = preferences.rightEdge,
            onSelect = { channel.invokeMethod("select", it) },
            onClose = { id ->
                if (id.isEmpty()) {
                    disable()
                } else {
                    channel.invokeMethod("close", id)
                }
            },
            onDrag = { dragging ->
                val opacity = if (dragging) 0f else 1f
                surface.alpha = opacity
                scrim.alpha = opacity
            },
        )
        val panel = surface
        val parent = panel.parent as ViewGroup
        scrim.alpha = 0f
        parent.addView(scrim, parent.indexOfChild(panel), LayoutParams(
            LayoutParams.MATCH_PARENT,
            LayoutParams.MATCH_PARENT,
        ))
        strip = row
        row.alpha = 0f
        row.doOnLayout {
            if (strip === row && !closing) animate(row, opening = true)
        }
        activity.addContentView(row, LayoutParams(
            LayoutParams.MATCH_PARENT,
            LayoutParams.MATCH_PARENT,
        ))
        return row
    }

    private fun dismiss() {
        if (!preferences.expanded || closing) return
        closing = true
        val row = strip
        if (row == null || !row.isLaidOut) finishClosing() else animate(row, opening = false)
    }

    private fun finishClosing() {
        hide(background = activity.moveTaskToBack(true))
    }

    private fun animate(row: BubbleStrip, opening: Boolean) {
        transition?.cancel()
        val panel = surface
        val location = IntArray(2)
        (panel.parent as View).getLocationOnScreen(location)
        val dx = preferences.anchor.x - location[0] - row.launcherX
        val dy = preferences.anchor.y - location[1] - row.launcherY
        panel.pivotX = row.launcherX
        panel.pivotY = row.launcherY
        row.pivotX = panel.pivotX
        row.pivotY = panel.pivotY
        val reveal = Rect()
        val from = if (opening) 0f else row.alpha
        val to = if (opening) 1f else 0f
        val animator = ValueAnimator.ofFloat(from, to).apply {
            duration = if (opening) 280 else 210
            interpolator = if (opening) {
                PathInterpolator(0.2f, 0f, 0.2f, 1f)
            } else {
                PathInterpolator(0.4f, 0f, 0.8f, 1f)
            }
            addUpdateListener {
                val t = it.animatedValue as Float
                val remaining = 1f - t
                val scale = 1f - 0.18f * remaining
                scrim.alpha = t
                panel.alpha = (t * 2f).coerceAtMost(1f)
                row.alpha = t
                panel.translationX = dx * remaining
                panel.translationY = dy * remaining
                row.translationX = panel.translationX
                row.translationY = panel.translationY
                reveal.set(bounds)
                reveal.bottom = bounds.top + (bounds.height() * t).toInt()
                panel.clipBounds = if (t == 1f) null else reveal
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
