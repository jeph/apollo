package io.jeph.apollo.assistant

import android.app.KeyguardManager
import android.provider.Settings
import android.view.WindowManager
import androidx.core.graphics.withScale
import androidx.core.os.bundleOf
import io.jeph.apollo.assistant.orb.OrbIdle
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.BUBBLE_DIAMETER
import io.jeph.apollo.overlay.DockPlace
import io.jeph.apollo.overlay.DockedBubble
import io.jeph.apollo.overlay.OVERLAY_TYPE
import io.jeph.apollo.overlay.afterFrame
import io.jeph.apollo.overlay.overlayContext
import io.jeph.apollo.overlay.safeArea

private const val START_POSITION = 0.7f

internal fun bubbleDescription(title: String, mood: OrbMood) = when (mood) {
    OrbMood.WORKING -> "$title, working"
    OrbMood.UNREAD -> "$title, new reply"
    else -> title
}

internal class AssistantBubble(
    private val app: ApolloApplication,
    private val onDismiss: () -> Unit
) {
    private val context by lazy { app.overlayContext() }
    private val density get() = context.resources.displayMetrics.density
    private val chats get() = app.overlayPreferences.takeIf { it.enabled }?.dock
    private var view: DockedBubble? = null
    var service: AssistantService? = null
        set(value) {
            field = value
            refresh()
        }
    var look: AssistantLook? = null
        set(value) {
            field = value
            refresh()
        }
    val kept get() = service != null && look?.title != null && Settings.canDrawOverlays(app)
    val screen
        get() = requireNotNull(context.getSystemService(WindowManager::class.java))
            .safeArea(context.resources)
    val place get() = window?.let { dock }
    val window get() = view?.takeIf { it.isAttachedToWindow }
    val dock: OrbPlace
        get() {
            val center = view().center
            return OrbPlace(center.x, center.y, BUBBLE_DIAMETER * density)
        }

    fun refresh() {
        val covered =
            app.assistant.sheet?.visible == true || app.overlayPreferences.activityVisible
        val look = look
        val title = look?.title
        if (title == null || covered || !kept) {
            view?.hide()
            return
        }
        view().apply {
            contentDescription = bubbleDescription(title, look.mood)
            show()
            invalidate()
        }
    }

    fun afterFrame(action: () -> Unit) {
        view?.takeIf { it.parent != null }?.afterFrame(action) ?: action()
    }

    private fun view() = view ?: createView().also { view = it }

    private fun createView(): DockedBubble {
        val orb = app.assistant.orb
        val keyguard = requireNotNull(app.getSystemService(KeyguardManager::class.java))
        val home = DockPlace(rightEdge = chats?.rightEdge != true, START_POSITION)
        return object : DockedBubble(context) {
            init {
                dock = BubbleDock(OVERLAY_TYPE, home, dismissAll = false, ::dismiss, ::chats)
                drawLeader = { canvas ->
                    val scale = 1 / density
                    val ball = OrbPlace(0f, 0f, BUBBLE_DIAMETER * size * density)
                    val locked = keyguard.isKeyguardLocked
                    val idle = if (locked) OrbIdle.STILL else OrbIdle.SLOSHING
                    canvas.withScale(scale, scale) {
                        orb.draw(this, ball, drawingTime, frames, idle)
                    }
                }
                setOnClickListener { service?.showSession(bundleOf(RESUME to true), 0) }
            }

            override fun show() {
                orb.mirrored = home.rightEdge
                super.show()
            }
        }
    }

    private fun dismiss() {
        look = null
        view = null
        onDismiss()
    }
}
