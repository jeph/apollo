package io.jeph.apollo.overlay

import android.animation.ValueAnimator
import android.content.ActivityNotFoundException
import android.content.Context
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
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class OverlayHost(
    private val context: Context,
    private val preferences: OverlayPreferences,
    messenger: BinaryMessenger,
    private val window: BubbleWindow? = null,
) {
    private val channel = MethodChannel(messenger, "apollo/bubbles")
    private var strip: BubbleStrip? = null
    private val scrim by lazy { View(context).apply { setOnClickListener { dismiss() } } }
    private val bounds = Rect()
    private var transition: ValueAnimator? = null
    private var panelReveal: ValueAnimator? = null
    private var progress = 0f
    private var expansion = 0f
    private val clip = Rect()
    private var closing = false
    private var openingSettings = false
    private val permitted get() = Settings.canDrawOverlays(context)
    private val surface get() = requireNotNull(window).surface

    init {
        channel.setMethodCallHandler(::handle)
        preferences.onDisabled = {
            if (preferences.expanded) background()
            channel.invokeMethod("disabled", null)
        }
    }

    fun start() {
        if (window == null) {
            preferences.updateActivityVisibility(true)
            return
        }
        if (preferences.expanded) return
        surface.alpha = 0f
        preferences.expanded = true
        channel.invokeMethod("visibility", true)
        attachStrip()
    }

    fun resume() {
        start()
        if (openingSettings) {
            openingSettings = false
            if (permitted) preferences.enabled = true
        }
        if (!preferences.enabled) return
        if (!permitted) {
            disable()
            return
        }
        if (preferences.refreshBubble == null) BubbleService.start(context)
    }

    private fun hide() {
        if (!preferences.expanded) return
        preferences.expanded = false
        val row = strip
        strip = null
        transition?.cancel()
        transition = null
        panelReveal?.cancel()
        panelReveal = null
        bounds.setEmpty()
        progress = 0f
        expansion = 0f
        closing = false
        row?.let { (it.parent as? ViewGroup)?.removeView(it) }
        (scrim.parent as? ViewGroup)?.removeView(scrim)
        surface.apply {
            clipBounds = null
            translationX = 0f
            translationY = 0f
            alpha = 0f
            scaleX = 1f
        }
        channel.invokeMethod("visibility", false)
        preferences.updateActivityVisibility(false)
    }

    fun stop() {
        hide()
        preferences.updateActivityVisibility(false)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        preferences.synced = false
        preferences.onDisabled = null
        stop()
    }

    private fun disable() {
        openingSettings = false
        preferences.disable()
        BubbleService.stop(context)
    }

    private fun enable() {
        if (permitted) {
            preferences.enabled = true
            BubbleService.start(context)
            return
        }
        val intent = Intent(
            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
            Uri.parse("package:${context.packageName}"),
        )
        context.startActivity(intent)
        openingSettings = true
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "state" -> Unit
            "openLink" -> {
                val uri = Uri.parse(call.arguments as String)
                result.success(window?.launch(uri))
                return
            }
            SCREENSHOT, "filePicker", MICROPHONE -> {
                if (window == null || !preferences.expanded || closing) {
                    result.success(null)
                } else {
                    window.action(call, result)
                }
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
            synced = call.argument<Boolean>("synced") == true,
        )
        val unread = preferences.count
        val threads = call.argument<List<Map<String, Any>>>("threads").orEmpty().map {
            val title = (it.getValue("title") as String).trim().ifEmpty { "Conversation" }
            val id = it.getValue("id") as String
            val status = when {
                preferences.pendingReply(id) -> BubbleStatus.UNREAD
                it["status"] == "working" -> BubbleStatus.WORKING
                it["status"] == "unread" -> BubbleStatus.UNREAD
                else -> BubbleStatus.IDLE
            }
            BubbleFace(
                id = id,
                title = title,
                glyph = it.getValue("emoji") as String,
                color = (it.getValue("color") as Number).toInt(),
                status = status,
            )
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
        preferences.scrim = requireNotNull(call.argument<Number>("scrim")).toInt()
        if (changed && !preferences.activityVisible && !preferences.expanded) {
            preferences.refreshBubble?.invoke()
        }
        if (!preferences.expanded || closing) return
        val row = strip ?: return
        val top = call.argument<Int>("panelTop")
        if (top == null) {
            if (panelReveal != null) row.visibility = View.INVISIBLE
            return
        }
        row.visibility = View.VISIBLE
        row.render(threads, front.id, unread, dark)
        val left = requireNotNull(call.argument<Int>("panelLeft"))
        val width = requireNotNull(call.argument<Int>("panelWidth"))
        val height = requireNotNull(call.argument<Int>("panelHeight"))
        bounds.set(left, top, left + width, top + height)
        scrim.setBackgroundColor(preferences.scrim)
        row.position(left, top, width)
        if (panelReveal == null) revealPanel()
    }

    private fun attachStrip() {
        val row = BubbleStrip(
            context,
            rightEdge = preferences.rightEdge,
            onSelect = { channel.invokeMethod("select", it) },
            onClose = { id ->
                if (id.isEmpty()) {
                    BubbleService.stop(context)
                    preferences.refreshBubble = null
                    background()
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
        row.render(preferences.threads, preferences.front.id, preferences.count, preferences.dark)
        val panel = surface
        val parent = panel.parent as ViewGroup
        scrim.setBackgroundColor(preferences.scrim)
        scrim.alpha = 0f
        parent.addView(scrim, parent.indexOfChild(panel), LayoutParams(
            LayoutParams.MATCH_PARENT,
            LayoutParams.MATCH_PARENT,
        ))
        strip = row
        row.doOnLayout {
            if (strip !== row || closing) return@doOnLayout
            animate(row, opening = true)
        }
        parent.addView(row, LayoutParams(
            LayoutParams.MATCH_PARENT,
            LayoutParams.MATCH_PARENT,
        ))
    }

    fun dismiss() {
        if (!preferences.expanded || closing || window?.busy == true) return
        closing = true
        val row = strip
        if (row == null || !row.isLaidOut) background() else animate(row, opening = false)
    }

    private fun background() {
        hide()
        window?.hide()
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
        if (!opening) panelReveal?.cancel()
        val from = progress
        val fromExpansion = expansion
        val animator = ValueAnimator.ofFloat(from, if (opening) 1f else 0f).apply {
            duration = if (opening) 170L else (140 * progress).toLong()
            interpolator = if (opening) OPENING_CURVE else PathInterpolator(0.32f, 0f, 0.2f, 1f)
            addUpdateListener {
                progress = it.animatedValue as Float
                val remaining = 1f - progress
                row.translationX = dx * remaining
                row.translationY = dy * remaining
                row.spread(progress)
                scrim.alpha = progress
                panel.translationX = row.translationX
                panel.translationY = row.translationY
                if (opening) return@addUpdateListener
                setExpansion(fromExpansion * (1f - it.animatedFraction))
                if (it.animatedFraction == 1f) finishCollapse(row)
            }
        }
        transition = animator
        if (!opening) {
            animator.start()
            return
        }
        animator.setCurrentFraction(0f)
        row.afterFrame {
            if (transition !== animator) return@afterFrame
            preferences.updateActivityVisibility(true)
            animator.start()
        }
    }

    private fun finishCollapse(row: BubbleStrip) {
        val dock = preferences.updateActivityVisibility(false)
        if (dock == null) {
            clearStrip(row)
            return
        }
        dock.afterFrame { clearStrip(row) }
    }

    private fun clearStrip(row: BubbleStrip) {
        if (strip !== row || !closing) return
        row.alpha = 0f
        row.afterFrame {
            if (strip === row && closing) background()
        }
    }

    private fun revealPanel() {
        val animator = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 140L
            interpolator = OPENING_CURVE
            addUpdateListener { setExpansion(it.animatedValue as Float) }
        }
        panelReveal = animator
        animator.start()
    }

    private fun setExpansion(value: Float) {
        expansion = value
        surface.alpha = (value * 2f).coerceAtMost(1f)
        surface.scaleX = 0.86f + 0.14f * value
        clip.set(bounds)
        clip.bottom = bounds.top + (bounds.height() * value).toInt()
        surface.clipBounds = if (value == 1f) null else clip
    }
}

private val OPENING_CURVE = PathInterpolator(0.22f, 0.32f, 0.32f, 1f)
