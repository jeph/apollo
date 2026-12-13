package io.jeph.apollo.overlay

import android.animation.ValueAnimator
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.graphics.Rect
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.View
import android.view.ViewGroup
import android.view.ViewGroup.LayoutParams
import android.view.WindowInsets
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
    private val scrim = View(activity).apply { setOnClickListener { dismiss() } }
    private val bounds = Rect()
    private var transition: ValueAnimator? = null
    private var progress = 0f
    private var closing = false
    private var pendingBackground = false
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
        pendingBackground = false
        if (intent.action != SHOW_BUBBLES || !preferences.enabled || !permitted) {
            hide()
            return
        }
        if (preferences.expanded) return
        surface.alpha = 0f
        preferences.expanded = true
        channel.invokeMethod("visibility", true)
    }

    fun start() {
        if (!preferences.expanded) preferences.activityVisible = true
    }

    fun resume() {
        start()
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
        progress = 0f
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
        }
        channel.invokeMethod("visibility", false)
        preferences.activityVisible = !background
    }

    fun stop() {
        pendingBackground = false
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
        val previousCount = preferences.count
        preferences.updateUnread(
            call.argument<List<String>>("unreadChats").orEmpty().toSet(),
            call.argument<Int>("inboxUnread") ?: 0,
            call.argument("reading"),
        )
        val unread = preferences.count
        val threads = call.argument<List<Map<String, String>>>("threads").orEmpty().map {
            val title = it.getValue("title").trim().ifEmpty { "Conversation" }
            val id = it.getValue("id")
            val status = when {
                preferences.pendingReply(id) -> BubbleStatus.UNREAD
                it["status"] == "working" -> BubbleStatus.WORKING
                it["status"] == "unread" -> BubbleStatus.UNREAD
                else -> BubbleStatus.IDLE
            }
            BubbleFace(id, title, status)
        }
        val selected = call.argument<String>("selected")
        val front = when (selected) {
            null -> BubbleFace.NEW_CHAT
            "" -> BubbleFace.LAUNCHER
            else -> threads.firstOrNull { it.id == selected } ?: BubbleFace.LAUNCHER
        }
        val dark = call.argument<Boolean>("dark") == true
        val changed = preferences.threads != threads || preferences.front != front ||
            preferences.dark != dark || previousCount != unread
        preferences.threads = threads
        preferences.front = front
        preferences.dark = dark
        if (changed && !preferences.activityVisible && !preferences.expanded) {
            preferences.refreshBubble?.invoke()
        }
        if (!preferences.expanded || closing) return
        val top = call.argument<Int>("panelTop")
        strip?.visibility = if (top == null) View.INVISIBLE else View.VISIBLE
        if (top == null) return
        val row = strip ?: attachStrip()
        row.render(threads, front.id, unread, dark)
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
                    BubbleService.stop(activity)
                    preferences.refreshBubble = null
                    hide(background = activity.moveTaskToBack(true))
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
        row.doOnLayout {
            if (strip !== row || closing) return@doOnLayout
            animate(row, opening = true)
            row.postOnAnimation {
                if (strip === row) preferences.activityVisible = true
            }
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
        val panel = surface
        pendingBackground = true
        hide(background = true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && panel.isHardwareAccelerated) {
            panel.viewTreeObserver.registerFrameCommitCallback {
                panel.postOnAnimation { backgroundAfterDraw() }
            }
            panel.invalidate()
        } else {
            panel.postOnAnimation { panel.postOnAnimation { backgroundAfterDraw() } }
        }
    }

    private fun backgroundAfterDraw() {
        if (!pendingBackground) return
        pendingBackground = false
        if (activity.moveTaskToBack(true)) return
        preferences.activityVisible = true
        surface.alpha = 1f
    }

    private fun updateDock(row: BubbleStrip, location: IntArray) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val types = WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()
        val safe = row.rootWindowInsets.getInsetsIgnoringVisibility(types)
        val density = row.resources.displayMetrics.density
        val width = row.width - safe.left - safe.right
        val height = row.height - safe.top - safe.bottom
        val x = safe.left + dockX(width, density, preferences.rightEdge)
        val y = safe.top + dockY(height, DOCK_INSET * density, preferences.verticalPosition)
        preferences.anchor.set(location[0] + x, location[1] + y)
    }

    private fun animate(row: BubbleStrip, opening: Boolean) {
        transition?.cancel()
        val panel = surface
        val location = IntArray(2)
        (panel.parent as View).getLocationOnScreen(location)
        if (!opening) updateDock(row, location)
        val anchor = preferences.anchor
        val dx = anchor.x - location[0] - row.selectedX
        val dy = anchor.y - location[1] - row.selectedY
        panel.pivotX = row.selectedX
        val reveal = Rect()
        val to = if (opening) 1f else 0f
        val from = progress
        val animator = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = if (opening) 170L else (140 * progress).toLong()
            interpolator = PathInterpolator(0.32f, 0f, 0.2f, 1f)
            addUpdateListener {
                progress = from + (to - from) * it.animatedFraction
                val remaining = 1f - progress
                val expansion = ((progress - 0.16f) / 0.84f).coerceIn(0f, 1f)
                row.translationX = dx * remaining
                row.translationY = dy * remaining
                row.spread(expansion)
                scrim.alpha = progress
                panel.translationX = row.translationX
                panel.translationY = row.translationY
                panel.alpha = (expansion * 2f).coerceAtMost(1f)
                panel.scaleX = 0.86f + 0.14f * expansion
                reveal.set(bounds)
                reveal.bottom = bounds.top + (bounds.height() * expansion).toInt()
                panel.clipBounds = if (progress == 1f) null else reveal
                if (!opening && it.animatedFraction == 1f) finishClosing()
            }
        }
        transition = animator
        animator.start()
    }
}
