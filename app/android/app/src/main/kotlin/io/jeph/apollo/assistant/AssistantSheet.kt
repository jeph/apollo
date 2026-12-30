package io.jeph.apollo.assistant

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.service.voice.VoiceInteractionSession
import android.view.Window
import android.view.WindowManager.LayoutParams
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.HomeSwipeLayout
import io.jeph.apollo.overlay.afterFrame
import io.jeph.apollo.overlay.changeWith

internal class AssistantSheet(
    private val app: ApolloApplication,
    private val session: VoiceInteractionSession,
    val window: Window,
    val stage: CaptureStage<Bitmap>,
    private val onClosed: () -> Unit
) {
    private val assistant = app.assistant
    private val context = session.context
    val orb = SheetOrb(context, assistant.orb)
    val prompts = SheetPrompts(session) { assistant.openings.open }
    val picker = SheetPicker(session) { assistant.openings.open }
    var visible = false
        private set

    /** The bubble's window is already up, but stays empty until the bubble has flown there. */
    var landing = false
        private set
    val shown get() = visible || assistant.openings.open
    val appearing get() = assistant.openings.open && !visible

    /**
     * Android hides a window from accessibility services if the ones above leave none of it free
     * for touches. Lines of a pixel are enough, and hardly any touch gets through them.
     */
    var hasGaps = false
        set(value) {
            field = value
            window.decorView.requestLayout()
        }
    val container = object : HomeSwipeLayout(context) {
        override fun onHomeSwipe() = hide()

        override fun onConfigurationChanged(newConfig: Configuration) {
            super.onConfigurationChanged(newConfig)
            window.matchBars(app, assistant.bubble.look)
        }
    }

    init {
        app.vacateEngine()
        container.addView(orb.view)
    }

    val handover = SheetHandover(container, orb) { assistant.openings.leaving(it) }
    private val card get() = handover.card

    fun open(resume: Boolean) {
        val appears = !assistant.openings.open
        val startsOver = appears && !resume && !assistant.bubble.kept
        // Dart has to cover the app before the lifecycle lets it draw again.
        assistant.openings.opened(resume, startsOver)
        when {
            appears -> appear(resume, startsOver)
            handover.givingBack -> stay()
            else -> prompts.end()
        }
    }

    private fun appear(resume: Boolean, startsOver: Boolean) {
        val waiting = orb.place ?: assistant.bubble.place
        assistant.bubble.hats.assistantOpens(isSeen = waiting != null)
        if (!resume) assistant.bubble.pinned = false
        val rest = assistant.bubble.sheetSeat
        // Starting Flutter blocks the main thread, so the bubble sets off first.
        val cold = app.chatEngine == null
        window.setTouchable(true)
        // While Flutter starts, the keyboard would cover the waiting bubble. Dart asks for it if no
        // Live call starts.
        window.opensWithKeyboard(!cold && assistant.bubble.opensToType(resume, startsOver))
        window.matchBars(app, assistant.bubble.look)
        if (cold) orb.appear(waiting, rest) else waiting?.let(orb::hold)
        container.afterFrame {
            if (!assistant.openings.open) return@afterFrame
            visible = true
            // Until now, the bubble's window may still be there from a landing, and stays empty.
            landing = false
            app.refreshBubbles()
            // The window manager takes a removed bubble off the screen a few frames later.
            container.afterFrames(LATCHING_FRAMES) {
                if (assistant.openings.open) assistant.captures.enter(stage)
            }
            if (!cold) return@afterFrame
            orb.fly(rest)
            openCard()
        }
        if (!cold) openCard()
    }

    private fun openCard() {
        val card = card ?: SheetCard(app, context, picker, dismiss = ::hide).also {
            handover.card = it
            container.addView(it.surface, 0)
            container.addView(it.bubble.view, 1, 1)
        }
        card.open()
    }

    fun hide(keepsBubble: Boolean = true) {
        when {
            !assistant.openings.open || handover.givingBack -> return
            visible && !prompts.showing && picker.action == null -> leave(keepsBubble)
            else -> session.hide()
        }
        if (!keepsBubble) assistant.bubble.remove()
    }

    private fun leave(keepsBubble: Boolean) {
        val card = card
        val dock = if (keepsBubble && assistant.bubble.kept) assistant.bubble.dock else null
        val from = handover.place
        // In a call, the row of the sheet has other places.
        if (assistant.bubble.look?.live == null) {
            handover.seat?.let(assistant.bubble::rememberSeat)
        }
        assistant.captures.leaveStage()
        window.setTouchable(false, focusable = true)
        // The sheet would jump in front of the keyboard if the window lost its focus now.
        window.insets.hide(WindowInsetsCompat.Type.ime())
        if (card == null || dock == null || from == null) {
            endOpening()
            return card?.drop(::left) ?: left()
        }
        handover.giveBack(card, from) {
            endOpening()
            card.drop {}
            landing = true
            assistant.bubble.refresh()
            orb.fly(dock, assistant.bubble.edge, ::left)
        }
    }

    private fun stay() {
        window.setTouchable(true)
        card?.bubble?.live = true
        handover.cancel()
        assistant.captures.enter(stage)
    }

    private fun left() {
        window.setTouchable(false)
        val showBubble = {
            visible = false
            landing = false
            app.refreshBubbles()
        }
        val bubble = assistant.bubble.window
        if (bubble != null) {
            // The bubble's soft edge would flash if both windows drew it, even for one frame.
            container.changeWith(bubble, change = {
                showBubble()
                orb.hide()
            }) { if (!assistant.openings.open) onClosed() }
            return
        }
        showBubble()
        assistant.bubble.afterFrame {
            if (assistant.openings.open) return@afterFrame
            orb.hide()
            onClosed()
        }
    }

    fun back() {
        if (assistant.openings.heard) card?.back() else hide()
    }

    fun close() {
        if (shown) assistant.captures.close()
        picker.close()
        handover.cancel()
        card?.stop()
        visible = false
        landing = false
        if (assistant.openings.open) endOpening()
        app.refreshBubbles()
    }

    private fun endOpening() {
        card?.close()
        card?.bubble?.live = false
        handover.seat = null
        assistant.openings.closed()
        prompts.end()
    }

    fun dispose() {
        if (shown) session.hide()
        close()
        card?.dispose()
        assistant.sheet = null
    }
}

private fun ApolloApplication.refreshBubbles() {
    val _ = overlayPreferences.refreshBubble?.invoke()
    assistant.bubble.refresh()
}

internal fun Window.setTouchable(touchable: Boolean, focusable: Boolean = touchable) {
    val blocked = if (touchable) 0 else LayoutParams.FLAG_NOT_TOUCHABLE
    val unfocused = if (focusable) 0 else LayoutParams.FLAG_NOT_FOCUSABLE
    setFlags(
        blocked or unfocused,
        LayoutParams.FLAG_NOT_TOUCHABLE or LayoutParams.FLAG_NOT_FOCUSABLE
    )
}

private val Window.insets get() = WindowCompat.getInsetsController(this, decorView)

// Android ignores Dart's request for the keyboard, which comes before the window has focus.
private fun Window.opensWithKeyboard(opens: Boolean) = setSoftInputMode(
    attributes.softInputMode and LayoutParams.SOFT_INPUT_MASK_ADJUST or
        if (opens) {
            LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE
        } else {
            LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN
        }
)

internal fun Window.matchBars(context: Context, look: AssistantLook?) {
    val configuration = context.resources.configuration
    val light = !configuration.isNight
    val card = look?.takeIf { it.coversNavigationBar }
    insets.apply {
        isAppearanceLightStatusBars = light
        isAppearanceLightNavigationBars =
            if (card == null) light else !card.appearance.isDark(configuration)
    }
    isNavigationBarContrastEnforced = card == null
}
