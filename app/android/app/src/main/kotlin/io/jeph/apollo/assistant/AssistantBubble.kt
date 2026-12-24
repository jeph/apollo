package io.jeph.apollo.assistant

import android.app.KeyguardManager
import android.content.Context
import android.content.SharedPreferences
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.edit
import androidx.core.graphics.withScale
import androidx.core.os.bundleOf
import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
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

internal fun bubbleDescription(title: String?, mood: OrbMood, needsAnswer: Boolean) = when (mood) {
    // The news may be from another chat than the last one, or from the Inbox.
    OrbMood.UNREAD -> if (needsAnswer) "Apollo, needs your answer" else "Apollo, something new"

    OrbMood.WORKING -> "${title ?: "Apollo"}, working"

    else -> title ?: "Apollo"
}

internal fun liveDescription(live: BubbleLook) = buildString {
    append("Apollo Live")
    if (live.look == LiveLook.MUTED) append(", muted")
    if (live.isHermesWorking) append(", working")
}

internal class AssistantBubble(
    private val app: ApolloApplication,
    private val onDismiss: () -> Unit
) : SharedPreferences.OnSharedPreferenceChangeListener {
    private val context by lazy { app.overlayContext() }
    private val density get() = context.resources.displayMetrics.density
    private val chats get() = app.overlayPreferences.takeIf { it.enabled }?.dock
    private val preferences =
        app.getSharedPreferences(BubbleMemory.FILE, Context.MODE_PRIVATE)
    private var memory = BubbleMemory(preferences.all)
    private var view: DockedBubble? = null
    var service: AssistantService? = null
        set(value) {
            field = value
            refresh()
        }
    var look: AssistantLook? = null
        set(value) {
            if (field?.live != value?.live) app.assistant.orb.live = value?.live
            field = value
            refresh()
        }
    private val allowed get() = service != null && Settings.canDrawOverlays(app)

    /**
     * Something was asked in the assistant or a Live call is on. Only that keeps Flutter and screen
     * looks going.
     */
    val holdsChat get() = allowed && (look?.title != null || look?.live != null)
    val kept get() = holdsChat || (allowed && memory.stays)
    var dismissed
        get() = memory.dismissed
        set(value) {
            if (memory.dismissed != value) {
                preferences.edit { putBoolean(BubbleMemory.DISMISSED, value) }
            }
        }
    private val working get() = look?.mood == OrbMood.WORKING
    val mood
        get() = look?.live?.look?.mood ?: when {
            working -> OrbMood.WORKING
            memory.hasNews || memory.needsAnswer -> OrbMood.UNREAD
            else -> OrbMood.RESTING
        }
    val chat get() = memory.chat(working)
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

    init {
        // Android keeps only a weak reference, and R8 drops a field that nothing else reads.
        preferences.registerOnSharedPreferenceChangeListener(this)
    }

    override fun onSharedPreferenceChanged(stored: SharedPreferences, key: String?) {
        memory = BubbleMemory(stored.all)
        refresh()
    }

    fun refresh() {
        val sheet = app.assistant.sheet
        val behindSheet = sheet?.visible == true && !sheet.landing
        if (behindSheet || app.overlayPreferences.activityVisible || !kept) {
            view?.let {
                it.hide()
                app.assistant.orb.settleLive()
            }
            return
        }
        val mood = mood
        app.assistant.orb.mood = mood
        view().apply {
            contentDescription = look?.live?.let(::liveDescription)
                ?: bubbleDescription(look?.title, mood, memory.needsAnswer)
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
                drawLeader = draw@{ canvas ->
                    if (app.assistant.sheet?.landing == true) return@draw
                    val scale = 1 / density
                    val ball = OrbPlace(0f, 0f, BUBBLE_DIAMETER * size * density)
                    val still = keyguard.isKeyguardLocked || look?.live?.look == LiveLook.MUTED
                    val idle = if (still) OrbIdle.STILL else OrbIdle.SLOSHING
                    val spot = OrbPlace(spot.x, spot.y, BUBBLE_DIAMETER * density)
                    canvas.withScale(scale, scale) {
                        orb.draw(this, ball, drawingTime, frames, idle, spot)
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
        dismissed = true
        look = null
        view = null
        onDismiss()
    }
}
