package io.jeph.apollo.assistant

import android.app.KeyguardManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.PointF
import android.graphics.RectF
import android.os.Bundle
import android.provider.Settings
import android.view.MotionEvent
import android.view.WindowManager
import android.view.accessibility.AccessibilityNodeInfo
import androidx.core.content.edit
import androidx.core.graphics.plus
import androidx.core.graphics.withScale
import androidx.core.os.bundleOf
import io.jeph.apollo.agent.agentName
import io.jeph.apollo.assistant.orb.AssistantOrb
import io.jeph.apollo.assistant.orb.LIVE_REACH
import io.jeph.apollo.assistant.orb.OrbEdge
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.drawPipUnseen
import io.jeph.apollo.assistant.orb.pip.hat.HAT_CHANGE_HEADROOM
import io.jeph.apollo.assistant.orb.pip.hat.HAT_CHANGE_REACH
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.assistant.orb.pip.hat.headroom
import io.jeph.apollo.assistant.orb.pip.hat.reach
import io.jeph.apollo.drawing.CanvasPen
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.BUBBLE_DIAMETER
import io.jeph.apollo.overlay.DockPlace
import io.jeph.apollo.overlay.DockedBubble
import io.jeph.apollo.overlay.afterFrame
import io.jeph.apollo.overlay.overlayContext
import io.jeph.apollo.overlay.safeArea
import kotlin.random.Random

private const val START_POSITION = 0.7f

/** Whether the sheet opens with a new chat to type in. [resume] is a tap on the bubble. */
internal fun AssistantBubble.opensToType(resume: Boolean, startsOver: Boolean) =
    (startsOver || showedNewChat) &&
        if (resume) look?.live == null && chat == null else !opensInLive

private fun SharedPreferences.recall(day: Day) = BubbleMemory(all, day)

private fun AssistantOrb.reach(hat: PipHat?) = if (needsRoom) HAT_CHANGE_REACH else hat.reach

private fun AssistantOrb.headroom(hat: PipHat?) =
    if (needsRoom) HAT_CHANGE_HEADROOM else hat.headroom

/**
 * Pip shows it only here, where nothing else is going on. If he sleeps or waves, the hat stays due
 * until he is ready for it.
 */
private fun AssistantBubble.changeHats(orb: AssistantOrb) {
    if (!orb.isReadyForHat && hats.prepareAnother()) return orb.getReadyForHat()
    val before = hat
    hats.changeIfDue()
    if (hat == before) return
    orb.showHatChange(before)
    refresh()
}

/** Not while Pip is busy with the last one, because drawing another would hold him up. */
internal fun AssistantBubble.prepareNextHat() {
    if (!isChangingHats) hats.prepareNext()
}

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
    private var view: DockedBubble? = null
    val hats = HatChanger(
        recall = { preferences.recall(it).hats },
        rotation = { memory.hats.rotation },
        prepare = { app.resources.drawPipUnseen(it) },
        wear = { hat, now ->
            preferences.edit {
                putString(BubbleMemory.HAT, hat.name.lowercase())
                putLong(BubbleMemory.HAT_CHANGED, now)
            }
        },
        onNewDay = { onSharedPreferenceChanged(preferences, null) },
        random = Random.Default,
        clock = System::currentTimeMillis,
        today = Calendar()::today
    )
    private var memory: BubbleMemory = preferences.recall(hats.day)
    private val side by lazy { BubbleSide(context, onApproval, ::act, ::showSide) }
    private val pen = CanvasPen()
    private val pop = BubblePop(pip = { app.assistant.orb.pop }, onGone = ::refresh)
    private lateinit var home: DockPlace

    /** On the display, when it was last drawn. */
    var drawnAt: OrbPlace? = null
        private set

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
            val wasLive = isLive
            field = value
            if (isLive != wasLive) {
                if (app.assistant.bubbleSheet?.shown != true) pop.prepare(view(), belongsHere)
                if (isLive) dismissed = false
            }
            refresh()
        }
    private val allowed get() = service != null && Settings.canDrawOverlays(app)

    private val isChatOn get() = look?.isChatOn == true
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

    private val chatsAreOpen
        get() = app.overlayPreferences.run { expanded && activityVisible }

    /** Apollo has nothing else to mute a call with or to hang up. */
    val belongsHere get() = kept && (isLive || !chatsAreOpen)

    /** What he leaves free in Apollo itself, as parts of Flutter's view. */
    var freeParts = emptyList<RectF>()
        set(value) {
            field = value
            view?.taken = taken
        }
    private val taken: List<RectF>
        get() {
            val corner = app.assistant.inAppSheet?.corner
            val isInApollo = corner != null && app.overlayPreferences.activityVisible
            return if (isInApollo) freeParts.map { it + PointF(corner) } else emptyList()
        }
    var dismissed
        get() = memory.dismissed
        set(value) {
            if (memory.dismissed == value) return
            preferences.edit {
                putBoolean(BubbleMemory.DISMISSED, value)
                if (value) remove(BubbleMemory.PINNED)
            }
        }
    var pinned
        get() = memory.pinned
        set(value) {
            if (memory.pinned == value) return
            preferences.edit { putBoolean(BubbleMemory.PINNED, value) }
        }
    val paired get() = memory.paired
    val opensInLive get() = memory.opensInLive
    val hat get() = memory.hats.hat
    val bedtime get() = memory.bedtime
    val showedNewChat get() = memory.showedNewChat
    private val working get() = look?.mood == OrbMood.WORKING
    val mood get() = memory.mood(working)
    val chat get() = memory.chat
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
    val edge get() = if (home.rightEdge) OrbEdge.RIGHT else OrbEdge.LEFT

    /** He keeps his hat on the way into the assistant, also while its window isn't there yet. */
    private val canChangeHats
        get() = app.assistant.shownSheet == null && !app.assistant.orb.isPerforming
    val isChangingHats get() = app.assistant.orb.isChangingHats

    init {
        // Android keeps only a weak reference, and R8 drops a field that nothing else reads.
        preferences.registerOnSharedPreferenceChangeListener(this)
    }

    override fun onSharedPreferenceChanged(stored: SharedPreferences, key: String?) {
        memory = stored.recall(hats.day)
        app.assistant.orb.hat = memory.hats.hat
        app.assistant.orb.bedtime = memory.bedtime
        refresh()
    }

    fun rememberSeat(seat: OrbPlace) {
        val fromRight = (screen.right - seat.centerX) / density
        if (memory.seatFromRight == fromRight) return
        preferences.edit { putFloat(BubbleMemory.SEAT_FROM_RIGHT, fromRight) }
    }

    fun refresh() {
        val sheet = app.assistant.bubbleSheet
        // The bubble would be gone for a moment before the sheet shows its own.
        if (sheet?.appearing == true) return
        val behindSheet = sheet?.visible == true && !sheet.landing
        if (behindSheet || hangingUp || !belongsHere) {
            side.hide()
            view?.takeIf { behindSheet || !pop.isLeaving }?.let {
                it.hide()
                if (!behindSheet) app.assistant.orb.settleLive()
            }
            return
        }
        pop.stay()
        val mood = mood
        app.assistant.orb.mood = mood
        view().apply {
            val agentName = app.agentName
            contentDescription = look?.callDescription?.let { "$agentName $it" }
                ?: memory.describe(agentName, look?.title, working)
            taken = this@AssistantBubble.taken
            show()
            invalidate()
        }
        showSide()
    }

    private fun showSide() {
        val look = look
        val call = look?.call
        if (call == null || view().dragged) return side.hide()
        side.show(look, call, CardSpot(dock, home.rightEdge, screen, view().alpha))
    }

    fun afterFrame(action: () -> Unit) {
        view?.takeIf { it.parent != null }?.afterFrame(action) ?: action()
    }

    private fun view() = view ?: createView().also { view = it }

    private fun createView(): DockedBubble {
        val orb = app.assistant.orb
        val keyguard = requireNotNull(app.getSystemService(KeyguardManager::class.java))
        home = DockPlace(rightEdge = chats?.rightEdge != true, START_POSITION)
        return object : DockedBubble(context) {
            // The bubble is only transparent while Android takes a picture of the screen.
            override val ignoresTouch get() = look?.live != null && alpha == 0f
            override val hangsUp get() = look?.live != null
            private val hasTime get() = !busy && canChangeHats
            override val reach
                get() = maxOf(
                    if (look?.live == null) super.reach else LIVE_REACH,
                    orb.reach(memory.hats.hat)
                )
            override val headroom get() = orb.headroom(memory.hats.hat)

            override fun onTouched() {
                orb.touch()
                invalidate()
            }

            override fun onPlaced() {
                if (isAttachedToWindow) showSide()
            }

            init {
                docking = Docking(::home, dismissAll = false, ::remove, ::chats)
                drawLeader = draw@{ canvas ->
                    if (app.assistant.bubbleSheet?.landing == true) return@draw
                    val isLocked = keyguard.isKeyguardLocked
                    val neededRoom = orb.needsRoom
                    val scale = 1 / density
                    val ball = OrbPlace(0f, 0f, BUBBLE_DIAMETER * size * density)
                    val still = isLocked || look?.live?.isSilent == true
                    val spot = OrbPlace(spot.x, spot.y, BUBBLE_DIAMETER * density)
                    orb.edge = this@AssistantBubble.edge
                    drawnAt = spot.copy(diameter = ball.diameter)
                    canvas.withScale(scale, scale) {
                        orb.draw(pen.on(this), ball, drawingTime, frames, still, spot)
                            ?.let(frames::next)
                    }
                    if (neededRoom && !orb.needsRoom) post(::refresh)
                    // A finger has the bubble until it lands, and its window changes with the hat.
                    // This comes last, as there may be no other frame once it stands still.
                    if (!isLocked && hasTime && hats.isDue) post { if (hasTime) changeHats(orb) }
                }
                setOnClickListener {
                    if (look?.live == null || isChatOn) openSheet() else side.toggleButtons()
                }
            }

            override fun onTap(release: MotionEvent) =
                (look?.live != null && side.wasClosedBy(release.downTime)) || super.onTap(release)

            override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
                super.onInitializeAccessibilityNodeInfo(info)
                look?.call?.let(info::nameLiveActions)
            }

            override fun performAccessibilityAction(action: Int, arguments: Bundle?): Boolean {
                val gesture = SideButtonKind.entries.find { it.action == action }?.gesture
                if (gesture == null || look?.live == null) {
                    return super.performAccessibilityAction(action, arguments)
                }
                act(gesture)
                return true
            }
        }
    }

    private fun act(gesture: BubbleGesture) {
        if (gesture == BubbleGesture.HANG_UP) {
            dismissed = false
            pinned = true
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
        view?.hide()
        view = null
        onDismiss()
        hats.prepareNext()
    }
}
