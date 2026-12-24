package io.jeph.apollo.overlay

import android.animation.ValueAnimator
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.Rect
import android.os.Build
import android.provider.Settings
import android.view.View
import android.view.ViewGroup.LayoutParams
import android.view.WindowInsets
import android.view.animation.PathInterpolator
import androidx.core.net.toUri
import androidx.core.view.doOnLayout
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class OverlayHost(
    private val context: Context,
    private val preferences: OverlayPreferences,
    messenger: BinaryMessenger,
    window: BubbleWindow? = null,
    private val onAction: (MethodCall, MethodChannel.Result) -> Unit = { _, reply ->
        reply.success(null)
    }
) {
    private val channel = MethodChannel(messenger, "apollo/bubbles")
    private val panel = window?.let { OverlayPanel(it, preferences, channel) }
    private var openingSettings = false
    private val permitted get() = Settings.canDrawOverlays(context)
    val expanded get() = panel?.active == true

    init {
        channel.setMethodCallHandler(::handle)
        preferences.onDisabled = {
            if (preferences.expanded) panel?.background()
            channel.invokeMethod("disabled", null)
        }
    }

    fun start() {
        if (panel == null) preferences.updateActivityVisibility(true) else panel.show()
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

    fun stop() {
        panel?.hide()
        preferences.updateActivityVisibility(false)
    }

    fun dismiss() {
        panel?.dismiss()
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
            "package:${context.packageName}".toUri()
        )
        context.startActivity(intent)
        openingSettings = true
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "openLink" -> {
                val uri = (call.arguments as String).toUri()
                result.success(panel?.window?.launch(uri))
            }

            SCREENSHOT, FILE_PICKER, MICROPHONE -> {
                if (panel != null && panel.active) {
                    panel.window.action(call, result)
                } else {
                    onAction(call, result)
                }
            }

            else -> handleState(call, result)
        }
    }

    private fun handleState(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "state" -> Unit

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
        result.success(
            mapOf(
                "enabled" to (preferences.enabled && permitted),
                "expanded" to preferences.expanded
            )
        )
    }

    private fun render(call: MethodCall) {
        if (!preferences.enabled) return
        val previousCount = preferences.count
        preferences.updateUnread(
            call.argument<List<String>>("unreadChats").orEmpty().toSet(),
            call.argument<Int>("inboxUnread") ?: 0,
            call.argument("reading"),
            synced = call.argument<Boolean>("synced") == true
        )
        val unread = preferences.count
        val threads = call.argument<List<Map<String, Any>>>("threads").orEmpty().map(::bubbleFace)
        val front = threads.selectedFace(call.argument("selected"))
        val dark = call.argument<Boolean>("dark") == true
        val changed = preferences.threads != threads ||
            preferences.front != front ||
            preferences.dark != dark ||
            previousCount != unread
        preferences.threads = threads
        preferences.front = front
        preferences.collapseTarget = call.argument("collapseTarget")
        preferences.dark = dark
        preferences.scrim = requireNotNull(call.argument<Number>("scrim")).toInt()
        if (changed && !preferences.activityVisible && !preferences.expanded) {
            val _ = preferences.refreshBubble?.invoke()
        }
        if (panel != null && panel.active) panel.render(call, unread)
    }

    private fun bubbleFace(thread: Map<String, Any>): BubbleFace {
        val id = thread.getValue("id") as String
        val status = when {
            preferences.pendingReply(id) -> BubbleStatus.UNREAD
            thread["status"] == "working" -> BubbleStatus.WORKING
            thread["status"] == "unread" -> BubbleStatus.UNREAD
            else -> BubbleStatus.IDLE
        }
        return BubbleFace(
            id = id,
            title = (thread.getValue("title") as String).trim().ifEmpty { "Conversation" },
            glyph = thread.getValue("emoji") as String,
            color = (thread.getValue("color") as Number).toInt(),
            status = status
        )
    }
}

private fun List<BubbleFace>.selectedFace(selected: String?) = when (selected) {
    null -> BubbleFace.NEW_CHAT
    "" -> BubbleFace.LAUNCHER
    else -> firstOrNull { it.id == selected } ?: BubbleFace.LAUNCHER
}

private class OverlayPanel(
    val window: BubbleWindow,
    private val preferences: OverlayPreferences,
    private val channel: MethodChannel
) {
    private val container = window.container
    private val surface = window.surface
    private val scrim = View(container.context).apply { setOnClickListener { dismiss() } }
    private var strip: BubbleStrip? = null
    private val bounds = Rect()
    private var transition: ValueAnimator? = null
    private var panelReveal: ValueAnimator? = null
    private var progress = 0f
    private var expansion = 0f
    private val clip = Rect()
    private var closing = false
    val active get() = preferences.expanded && !closing

    fun hide() {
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
        if (row != null) container.removeView(row)
        container.removeView(scrim)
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

    fun render(call: MethodCall, unread: Int) {
        val row = strip ?: return
        val top = call.argument<Int>("panelTop")
        if (top == null) {
            if (panelReveal != null) row.visibility = View.INVISIBLE
            return
        }
        row.visibility = View.VISIBLE
        row.render(preferences.threads, preferences.front.id, unread, preferences.dark)
        val left = requireNotNull(call.argument<Int>("panelLeft"))
        val width = requireNotNull(call.argument<Int>("panelWidth"))
        val height = requireNotNull(call.argument<Int>("panelHeight"))
        bounds.set(left, top, left + width, top + height)
        scrim.setBackgroundColor(preferences.scrim)
        row.position(left, top, width)
        if (panelReveal == null) revealPanel()
    }

    fun show() {
        if (preferences.expanded) return
        surface.alpha = 0f
        preferences.expanded = true
        channel.invokeMethod("visibility", true)
        val row = BubbleStrip(
            container.context,
            rightEdge = preferences.dock.rightEdge,
            onSelect = { id ->
                if (collapsesPanel(id, preferences.collapseTarget)) {
                    dismiss()
                } else {
                    channel.invokeMethod("select", id)
                }
            },
            onClose = { id ->
                if (id.isEmpty()) {
                    BubbleService.stop(container.context)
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
            }
        )
        row.render(preferences.threads, preferences.front.id, preferences.count, preferences.dark)
        scrim.setBackgroundColor(preferences.scrim)
        scrim.alpha = 0f
        container.addView(
            scrim,
            container.indexOfChild(surface),
            LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)
        )
        strip = row
        row.doOnLayout {
            if (strip !== row || closing) return@doOnLayout
            animate(row, opening = true)
        }
        container.addView(row, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))
    }

    fun dismiss() {
        if (!active || window.busy) return
        closing = true
        val row = strip
        if (row == null || !row.isLaidOut) background() else animate(row, opening = false)
    }

    fun background() {
        hide()
        window.hide()
    }

    private fun updateDock(row: BubbleStrip, location: IntArray) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val types = WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()
        val safe = row.rootWindowInsets.getInsetsIgnoringVisibility(types)
        val density = row.resources.displayMetrics.density
        val width = row.width - safe.left - safe.right
        val height = row.height - safe.top - safe.bottom
        val x = safe.left + dockX(width, density, preferences.dock.rightEdge)
        val y = safe.top + dockY(height, DOCK_INSET * density, preferences.dock.verticalPosition)
        preferences.dock.anchor.set(location[0] + x, location[1] + y)
    }

    private fun animate(row: BubbleStrip, opening: Boolean) {
        transition?.cancel()
        val location = IntArray(2)
        container.getLocationOnScreen(location)
        if (!opening) updateDock(row, location)
        val anchor = preferences.dock.anchor
        val dx = anchor.x - location[0] - row.selectedX
        val dy = anchor.y - location[1] - row.selectedY
        surface.pivotX = row.selectedX
        if (!opening) panelReveal?.cancel()
        val from = progress
        val fromExpansion = expansion
        val animator = ValueAnimator.ofFloat(from, if (opening) 1f else 0f).apply {
            duration = if (opening) 170L else (140 * progress).toLong()
            interpolator = if (opening) OPENING_CURVE else CLOSING_CURVE
            addUpdateListener {
                progress = it.animatedValue as Float
                val remaining = 1f - progress
                row.translationX = dx * remaining
                row.translationY = dy * remaining
                row.spread(progress)
                scrim.alpha = progress
                surface.translationX = row.translationX
                surface.translationY = row.translationY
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
        surface.scaleX = INITIAL_PANEL_SCALE + PANEL_SCALE_RANGE * value
        clip.set(bounds)
        clip.bottom = bounds.top + (bounds.height() * value).toInt()
        surface.clipBounds = if (value == 1f) null else clip
    }
}

private const val PANEL_SCALE_RANGE = 0.14f
private const val INITIAL_PANEL_SCALE = 1f - PANEL_SCALE_RANGE
private val OPENING_CURVE = PathInterpolator(0.22f, 0.32f, 0.32f, 1f)
private val CLOSING_CURVE = PathInterpolator(0.32f, 0f, 0.2f, 1f)
