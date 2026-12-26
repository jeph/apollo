package io.jeph.apollo.assistant

import android.app.KeyguardManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Rect
import android.os.Bundle
import android.provider.Settings
import android.view.MotionEvent
import android.view.WindowManager
import android.view.accessibility.AccessibilityNodeInfo
import androidx.core.content.edit
import androidx.core.graphics.withScale
import androidx.core.os.bundleOf
import androidx.core.view.ViewCompat
import io.jeph.apollo.R
import io.jeph.apollo.agent.agentName
import io.jeph.apollo.assistant.orb.LIVE_REACH
import io.jeph.apollo.assistant.orb.OrbEdge
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.BUBBLE_DIAMETER
import io.jeph.apollo.overlay.DockPlace
import io.jeph.apollo.overlay.DockedBubble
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

/** Whether the sheet opens with a new chat to type in. [resume] is a tap on the bubble. */
internal fun AssistantBubble.opensToType(resume: Boolean, startsOver: Boolean) =
    (startsOver || showedNewChat) &&
        if (resume) look?.live == null && chat == null else !opensInLive

internal fun AssistantBubble.openSheet() {
    service?.showSession(bundleOf(RESUME to true), 0)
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
    private val side by lazy { BubbleSide(context, onApproval, ::act, ::showSide) }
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
            if (value == null) hangingUp = false
            livePlace = value?.live?.let { livePlace ?: LivePlace.next(livePlaces, chats) }
            field = value
            refresh()
        }
    private val allowed get() = service != null && Settings.canDrawOverlays(app)

    private val isLive get() = look?.live != null
    private val keepsChat get() = look?.keepsChat == true

    /**
     * Something was asked in the assistant or a Live call is on. Only that keeps Flutter and screen
     * looks going, and without the bubble until Hermes is done.
     */
    val holdsChat
        get() = allowed &&
            memory.holdsChat(isLive, keepsChat, isWorking = working && look?.title != null)
    val kept get() = allowed && memory.showsBubble(isLive, keepsChat)
    var dismissed
        get() = memory.dismissed
        set(value) {
            if (memory.dismissed == value) return
            preferences.edit {
                putBoolean(BubbleMemory.DISMISSED, value)
                if (value) remove(BubbleMemory.OUTLIVES_CALL)
            }
        }
    var outlivesCall
        get() = memory.outlivesCall
        set(value) {
            if (memory.outlivesCall == value) return
            preferences.edit { putBoolean(BubbleMemory.OUTLIVES_CALL, value) }
        }
    val opensInLive get() = memory.opensInLive
    val style get() = memory.style
    val showedNewChat get() = memory.showedNewChat
    private val sharingButton get() = look?.sharing?.button(context)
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
        app.assistant.orb.style = memory.style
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
            val title = look?.title?.takeIf { working || memory.showedChat }
            contentDescription = look?.live?.let { liveDescription(agentName, it, look?.sharing) }
                ?: bubbleDescription(agentName, title, mood, memory.needsAnswer)
            show()
            invalidate()
        }
        showSide()
    }

    private fun showSide() {
        val look = look
        val live = look?.live
        if (live == null || view().dragged) return side.hide()
        side.show(look, live, CardSpot(dock, home.rightEdge, screen, view().alpha))
    }

    fun afterFrame(action: () -> Unit) {
        view?.takeIf { it.parent != null }?.afterFrame(action) ?: action()
    }

    private fun view() = view ?: createView().also { view = it }

    private fun createView(): DockedBubble {
        val orb = app.assistant.orb
        val keyguard = requireNotNull(app.getSystemService(KeyguardManager::class.java))
        ownPlace = DockPlace(rightEdge = chats?.rightEdge != true, START_POSITION)
        return object : DockedBubble(context) {
            // The bubble is only transparent while Android takes a picture of the screen.
            override val ignoresTouch get() = look?.live != null && alpha == 0f
            override val hangsUp get() = look?.live != null
            override val reach get() = if (look?.live == null) super.reach else LIVE_REACH

            override fun onPlaced() {
                if (isAttachedToWindow) showSide()
            }

            init {
                dock = BubbleDock(::home, dismissAll = false, ::remove, ::chats)
                drawLeader = draw@{ canvas ->
                    if (app.assistant.sheet?.landing == true) return@draw
                    val scale = 1 / density
                    val ball = OrbPlace(0f, 0f, BUBBLE_DIAMETER * size * density)
                    val still = keyguard.isKeyguardLocked || look?.live?.isSilent == true
                    val spot = OrbPlace(spot.x, spot.y, BUBBLE_DIAMETER * density)
                    orb.edge = if (home.rightEdge) OrbEdge.RIGHT else OrbEdge.LEFT
                    canvas.withScale(scale, scale) {
                        orb.draw(this, ball, drawingTime, frames, still, spot)
                        if (look?.sharing?.state == SharingState.ON) {
                            withScale(size, size) {
                                badge.draw(this, orb.sharingBadge, home.rightEdge)
                            }
                        }
                    }
                }
                setOnClickListener {
                    if (look?.live == null) openSheet() else side.toggleButtons()
                }
            }

            override fun onTap(release: MotionEvent) =
                (look?.live != null && side.wasClosedBy(release.downTime)) || super.onTap(release)

            override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
                super.onInitializeAccessibilityNodeInfo(info)
                look?.live?.let {
                    info.nameLiveActions(
                        it.muteButton(context),
                        sharingButton,
                        hangUpButton(context)
                    )
                }
            }

            override fun performAccessibilityAction(action: Int, arguments: Bundle?): Boolean {
                val gesture = when (action) {
                    R.id.toggle_mute -> BubbleGesture.TOGGLE_MUTE
                    R.id.open_live_chat -> BubbleGesture.OPEN_CHAT
                    R.id.toggle_sharing -> sharingButton?.gesture
                    R.id.hang_up -> BubbleGesture.HANG_UP
                    else -> null
                }
                if (gesture == null || look?.live == null) {
                    return super.performAccessibilityAction(action, arguments)
                }
                act(gesture)
                return true
            }

            override fun show() {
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

    private fun act(gesture: BubbleGesture) {
        if (gesture == BubbleGesture.HANG_UP) {
            // The bubble would otherwise jump to where it was before the call.
            livePlace?.let { ownPlace.moveTo(it.rightEdge, it.verticalPosition) }
            dismissed = false
            outlivesCall = true
        }
        onGesture(gesture)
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
        hangingUp = false
        view = null
        onDismiss()
    }
}
