package io.jeph.apollo.assistant

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.service.voice.VoiceInteractionSession
import android.view.Window
import android.view.WindowManager.LayoutParams
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.HomeSwipeLayout

internal class AssistantSheet(
    app: ApolloApplication,
    private val session: VoiceInteractionSession,
    val window: Window,
    val stage: CaptureStage<Bitmap>,
    private val onClosed: () -> Unit
) : BubbleSheet(app, inApp = false) {
    private val context = session.context
    override val orb = SheetOrb(context, assistant.orb)
    val prompts = SheetPrompts(session) { assistant.openings.open }
    val picker = SheetPicker(session) { assistant.openings.open }
    override val canLeave get() = visible && !prompts.showing && picker.action == null

    /** Starting Flutter blocks the main thread, so the bubble sets off first. */
    private var cold = false

    /**
     * Android hides a window from accessibility services if the ones above leave none of it free
     * for touches. Lines of a pixel are enough, and hardly any touch gets through them.
     */
    var hasGaps = false
        set(value) {
            field = value
            window.decorView.requestLayout()
        }
    override val container = object : HomeSwipeLayout(context) {
        override fun onHomeSwipe() = hide()

        override fun onConfigurationChanged(newConfig: Configuration) {
            super.onConfigurationChanged(newConfig)
            window.matchBars(app, assistant.bubble.look)
        }
    }
    private var card: SheetCard? = null

    init {
        app.vacateEngine()
        container.addView(orb.view)
    }

    override fun appear(waiting: OrbPlace?, resume: Boolean, startsOver: Boolean) {
        cold = app.chatEngine == null
        window.setTouchable(true)
        // While Flutter starts, the keyboard would cover the waiting bubble. Dart asks for it if no
        // Live call starts.
        window.opensWithKeyboard(!cold && assistant.bubble.opensToType(resume, startsOver))
        window.matchBars(app, assistant.bubble.look)
        if (cold) {
            orb.appear(waiting, assistant.bubble.sheetSeat)
        } else {
            waiting?.let(orb::hold)
            openCard()
        }
    }

    private fun openCard() {
        val card = card ?: SheetCard(app, context, picker, dismiss = ::hide).also {
            card = it
            handover.card = it
            container.addView(it.surface, 0)
            container.addView(it.bubble.view, 1, 1)
        }
        card.open()
    }

    override fun on(step: SheetStep) {
        when (step) {
            SheetStep.REOPENED -> prompts.end()

            SheetStep.VISIBLE -> appeared()

            SheetStep.LEAVING -> leaving()

            SheetStep.STAYING -> {
                window.setTouchable(true)
                assistant.captures.enter(stage)
            }

            SheetStep.GONE -> window.setTouchable(false)

            SheetStep.VANISHING -> session.hide()

            SheetStep.CLOSED -> onClosed()
        }
    }

    private fun appeared() {
        // The window manager takes a removed bubble off the screen a few frames later.
        container.afterFrames(LATCHING_FRAMES) {
            if (assistant.openings.open) assistant.captures.enter(stage)
        }
        if (!cold) return
        orb.fly(assistant.bubble.sheetSeat)
        openCard()
    }

    private fun leaving() {
        // In a call, the row of the sheet has other places.
        if (assistant.bubble.look?.live == null) {
            handover.seat?.let(assistant.bubble::rememberSeat)
        }
        assistant.captures.leaveStage()
        window.setTouchable(false, focusable = true)
        // The sheet would jump in front of the keyboard if the window lost its focus now.
        window.insets.hide(WindowInsetsCompat.Type.ime())
    }

    override fun slideOut(onEnd: () -> Unit) = card?.drop(onEnd) ?: onEnd()

    fun back() {
        if (assistant.openings.heard) card?.back() else hide()
    }

    override fun close() {
        if (shown) assistant.captures.close()
        picker.close()
        card?.stop()
        super.close()
    }

    override fun endOpening() {
        card?.close()
        super.endOpening()
        prompts.end()
    }

    fun dispose() {
        if (shown) session.hide()
        close()
        card?.dispose()
        assistant.sheet = null
    }
}

internal fun Window.setTouchable(touchable: Boolean, focusable: Boolean = touchable) {
    val blocked = if (touchable) 0 else LayoutParams.FLAG_NOT_TOUCHABLE
    val unfocused = if (focusable) 0 else LayoutParams.FLAG_NOT_FOCUSABLE
    setFlags(
        blocked or unfocused,
        LayoutParams.FLAG_NOT_TOUCHABLE or LayoutParams.FLAG_NOT_FOCUSABLE
    )
}

internal val Window.insets get() = WindowCompat.getInsetsController(this, decorView)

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
