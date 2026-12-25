package io.jeph.apollo.assistant

import android.app.KeyguardManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Rect
import android.os.Bundle
import android.provider.Settings
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.view.WindowManager
import android.view.accessibility.AccessibilityNodeInfo
import androidx.core.content.edit
import androidx.core.graphics.withScale
import androidx.core.os.bundleOf
import androidx.core.view.ViewCompat
import io.jeph.apollo.R
import io.jeph.apollo.agent.agentName
import io.jeph.apollo.assistant.orb.LiveLook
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

internal fun bubbleDescription(
    agentName: String,
    title: String?,
    mood: OrbMood,
    needsAnswer: Boolean
) = when (mood) {
    // The news may be from another chat than the last one, or from the Inbox.
    OrbMood.UNREAD ->
        if (needsAnswer) "$agentName, needs your answer" else "$agentName, something new"

    OrbMood.WORKING -> "${title ?: agentName}, working"

    else -> title ?: agentName
}

/** A call goes on over other apps. Its bubble then stays for what Hermes still does after it. */
internal fun AssistantBubble.appLeft() {
    if (look?.live != null) dismissed = false
}

internal class AssistantBubble(
    private val app: ApolloApplication,
    private val onGesture: (BubbleGesture) -> Unit,
    onApproval: (approval: String, choice: String) -> Unit,
    private val onDismiss: () -> Unit
) : SharedPreferences.OnSharedPreferenceChangeListener {
    private val context by lazy { app.overlayContext() }
    private val density get() = context.resources.displayMetrics.density
    private val chats get() = app.overlayPreferences.takeIf { it.enabled }?.dock
    private val preferences =
        app.getSharedPreferences(BubbleMemory.FILE, Context.MODE_PRIVATE)
    private var memory = BubbleMemory(preferences.all)
    private var view: DockedBubble? = null
    private val side by lazy { BubbleSide(context, onApproval, onGesture) }
    private val badge by lazy { SharingBadge(context.resources) }
    private val livePlaces = PreferencesLivePlaceStore(app)
    private var livePlace: LivePlace? = null
    private lateinit var ownPlace: DockPlace
    private val home get() = livePlace ?: ownPlace

    /** Dropped on the X, but Dart hasn't ended the call yet. */
    private var hangingUp = false
    var service: AssistantService? = null
        set(value) {
            field = value
            refresh()
        }
    var look: AssistantLook? = null
        set(value) {
            if (field?.live != value?.live) app.assistant.orb.live = value?.live
            livePlace = value?.live?.let { livePlace ?: LivePlace.next(livePlaces, chats) }
            if (value == null) hangingUp = false
            field = value
            refresh()
        }
    private val allowed get() = service != null && Settings.canDrawOverlays(app)

    /**
     * Something was asked in the assistant or a Live call is on. Only that keeps Flutter and screen
     * looks going.
     */
    val holdsChat get() = allowed && memory.holdsChat(look?.title, isLive = look?.live != null)
    val kept get() = holdsChat || (allowed && memory.stays)
    var dismissed
        get() = memory.dismissed
        set(value) {
            if (memory.dismissed != value) {
                preferences.edit { putBoolean(BubbleMemory.DISMISSED, value) }
            }
        }
    val opensInLive get() = memory.opensInLive
    private val sharingOffer get() = look?.sharing?.offer(context)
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
            .safeArea()
    val sheetSeat get() = restingSeat(screen, density, memory.seatFromRight)
    val place get() = window?.let { dock }
    val window get() = view?.takeIf { it.isAttachedToWindow }
    val windows get() = listOfNotNull(window) + side.windows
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

    fun rememberSeat(seat: OrbPlace) {
        val fromRight = (screen.right - seat.centerX) / density
        if (memory.seatFromRight == fromRight) return
        preferences.edit { putFloat(BubbleMemory.SEAT_FROM_RIGHT, fromRight) }
    }

    fun refresh() {
        val sheet = app.assistant.sheet
        // The bubble would be gone for a moment before the sheet shows its own.
        if (sheet?.appearing == true) return
        val behindSheet = sheet?.visible == true && !sheet.landing
        // Apollo has nothing else to mute a call with or to hang up.
        val inApp = app.overlayPreferences.activityVisible && look?.live == null
        val covered = behindSheet || inApp
        if (covered || hangingUp || !kept) {
            side.hide()
            view?.let {
                it.hide()
                app.assistant.orb.settleLive()
            }
            return
        }
        val mood = mood
        app.assistant.orb.mood = mood
        livePlace?.rest(app.overlayPreferences.activityVisible, screen.height() / density)
        view().apply {
            val agentName = app.agentName
            contentDescription = look?.live?.let { liveDescription(agentName, it, look?.sharing) }
                ?: bubbleDescription(agentName, look?.title, mood, memory.needsAnswer)
            show()
            invalidate()
        }
        showSide()
    }

    private fun showSide() {
        val look = look?.takeIf { it.live != null }
        if (look == null || view().dragged) return side.hide()
        side.show(look, CardSpot(dock, home.rightEdge, screen, view().alpha))
    }

    fun afterFrame(action: () -> Unit) {
        view?.takeIf { it.parent != null }?.afterFrame(action) ?: action()
    }

    private fun view() = view ?: createView().also { view = it }

    private fun createView(): DockedBubble {
        val orb = app.assistant.orb
        val keyguard = requireNotNull(app.getSystemService(KeyguardManager::class.java))
        ownPlace = DockPlace(rightEdge = chats?.rightEdge != true, START_POSITION)
        val taps = LiveTaps(
            ViewConfiguration.getDoubleTapTimeout(),
            ViewConfiguration::getLongPressTimeout
        )
        return object : DockedBubble(context) {
            // The bubble is only transparent while Android takes a picture of the screen.
            override val ignoresTouch get() = look?.live != null && alpha == 0f
            override val hangsUp get() = look?.live != null
            override val dragsOnlyWhenMoved get() = look?.live != null

            override fun onPlaced() {
                if (isAttachedToWindow) showSide()
            }

            override fun onHeld() {
                if (look?.let(side::offerSharing) != true) return
                performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                showSide()
            }

            init {
                dock = BubbleDock(OVERLAY_TYPE, ::home, dismissAll = false, ::remove, ::chats)
                drawLeader = draw@{ canvas ->
                    if (app.assistant.sheet?.landing == true) return@draw
                    val scale = 1 / density
                    val ball = OrbPlace(0f, 0f, BUBBLE_DIAMETER * size * density)
                    val still = keyguard.isKeyguardLocked || look?.live?.look == LiveLook.MUTED
                    val spot = OrbPlace(spot.x, spot.y, BUBBLE_DIAMETER * density)
                    canvas.withScale(scale, scale) {
                        orb.draw(this, ball, drawingTime, frames, still, spot)
                        if (look?.sharing?.state == SharingState.ON) {
                            withScale(size, size) { badge.draw(this, home.rightEdge) }
                        }
                    }
                }
                setOnClickListener {
                    if (look?.live == null) openSheet() else onGesture(BubbleGesture.TAP)
                }
            }

            override fun onTap(release: MotionEvent) =
                if (look?.live == null) super.onTap(release) else onLiveTap(release)

            private fun onLiveTap(release: MotionEvent) =
                when (val gesture = taps.gesture(release.downTime, release.eventTime)) {
                    null -> true

                    BubbleGesture.TAP -> super.onTap(release)

                    else -> {
                        onGesture(gesture)
                        true
                    }
                }

            override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
                super.onInitializeAccessibilityNodeInfo(info)
                look?.live?.let { info.nameLiveActions(it, sharingOffer?.label) }
            }

            override fun performAccessibilityAction(action: Int, arguments: Bundle?): Boolean {
                val gesture = when (action) {
                    R.id.open_live_chat -> BubbleGesture.DOUBLE_TAP
                    R.id.toggle_sharing -> sharingOffer?.gesture
                    else -> null
                }
                if (gesture == null || look?.live == null) {
                    return super.performAccessibilityAction(action, arguments)
                }
                onGesture(gesture)
                return true
            }

            override fun show() {
                orb.mirrored = home.rightEdge
                super.show()
                claimDrags()
            }

            override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
                super.onLayout(changed, l, t, r, b)
                claimDrags()
            }

            /** Android would otherwise go back when the bubble is dragged off the edge. */
            private fun claimDrags() {
                val claimed = if (look?.live == null) null else Rect(0, 0, width, height)
                ViewCompat.setSystemGestureExclusionRects(this, listOfNotNull(claimed))
            }
        }
    }

    fun openSheet() {
        service?.showSession(bundleOf(RESUME to true), 0)
    }

    /** What the X does. */
    fun remove() {
        if (look?.live == null) return dismiss()
        hangingUp = true
        refresh()
        onGesture(BubbleGesture.DROP)
    }

    /** Removes the bubble as the X always does, but only now that the microphone is free. */
    fun callEnded() {
        if (hangingUp && look?.live == null) dismiss()
    }

    private fun dismiss() {
        dismissed = true
        look = null
        view = null
        onDismiss()
    }
}
