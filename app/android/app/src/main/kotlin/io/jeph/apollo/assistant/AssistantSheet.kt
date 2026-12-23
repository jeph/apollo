package io.jeph.apollo.assistant

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.net.Uri
import android.service.voice.VoiceInteractionSession
import android.view.Window
import android.view.WindowManager.LayoutParams
import androidx.core.view.WindowCompat
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.HomeSwipeLayout
import io.jeph.apollo.overlay.afterFrame
import io.jeph.apollo.overlay.openLink

internal class AssistantSheet(
    private val app: ApolloApplication,
    private val session: VoiceInteractionSession,
    private val window: Window,
    private val stage: CaptureStage<Bitmap>,
    private val onClosed: () -> Unit
) {
    private val assistant = app.assistant
    private val context = session.context
    val orb = SheetOrb(context, assistant.orb, assistant::tapped)
    private var card: SheetCard? = null
    val prompts = SheetPrompts(session) { assistant.openings.open }
    var visible = false
        private set
    val shown get() = visible || assistant.openings.open
    val container = object : HomeSwipeLayout(context) {
        override fun onHomeSwipe() = hide()
    }

    init {
        app.vacateEngine()
        container.addView(orb.view)
    }

    fun open(resume: Boolean) {
        val appears = !assistant.openings.open
        // Dart has to cover the app before the lifecycle lets it draw again.
        assistant.openings.opened(resume)
        if (appears) appear() else prompts.end()
        if (!resume) assistant.orb.mood = OrbMood.LISTENING
    }

    fun follow(look: AssistantLook) {
        orb.follow(look.orb)
        card?.reveal()
    }

    private fun appear() {
        val density = container.resources.displayMetrics.density
        val rest = restingSeat(assistant.bubble.screen, density)
        val current = assistant.bubble.place ?: orb.place.takeIf { visible }
        // Starting Flutter blocks the main thread, so the orb is drawn first, already in its seat.
        val cold = app.chatEngine == null
        window.setTouchable(true)
        window.matchBarsToTheme(app)
        orb.enter(from = if (cold) rest else current, rest, stale = assistant.bubble.look?.orb)
        container.afterFrame {
            if (!assistant.openings.open) return@afterFrame
            visible = true
            app.refreshBubbles()
            // The window manager takes a removed bubble off the screen a few frames later.
            container.afterFrames(LATCHING_FRAMES) {
                if (assistant.openings.open) assistant.captures.enter(stage)
            }
            orb.takeSeat()
            if (cold) openCard()
        }
        if (!cold) openCard()
    }

    private fun openCard() {
        val card = card ?: SheetCard(app, context, dismiss = ::hide).also {
            card = it
            container.addView(it.surface, 0)
            // A window that is already drawn gives a late child its insets a frame too late.
            container.rootWindowInsets?.let(it.surface::dispatchApplyWindowInsets)
        }
        card.open()
    }

    fun hide() {
        when {
            !assistant.openings.open -> return
            visible && !prompts.showing -> leave()
            else -> session.hide()
        }
    }

    private fun leave() {
        val dock = if (assistant.bubble.kept) assistant.bubble.dock else null
        assistant.captures.leaveStage()
        endOpening()
        window.setTouchable(false)
        card?.drop()
        orb.leave(dock) {
            visible = false
            app.refreshBubbles()
            assistant.bubble.afterFrame { if (!assistant.openings.open) onClosed() }
        }
    }

    fun back() {
        if (assistant.openings.heard) card?.back() else hide()
    }

    fun launch(uri: Uri): Boolean {
        val opened = context.openLink(uri)
        if (opened) hide()
        return opened
    }

    fun close() {
        if (shown) assistant.captures.close()
        orb.stop()
        card?.stop()
        visible = false
        if (assistant.openings.open) endOpening()
        app.refreshBubbles()
    }

    private fun endOpening() {
        card?.close()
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

internal fun Window.setTouchable(touchable: Boolean) {
    val mask = LayoutParams.FLAG_NOT_TOUCHABLE or LayoutParams.FLAG_NOT_FOCUSABLE
    setFlags(if (touchable) 0 else mask, mask)
}

private fun Window.matchBarsToTheme(context: Context) {
    val night = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
    val light = night != Configuration.UI_MODE_NIGHT_YES
    WindowCompat.getInsetsController(this, decorView).apply {
        isAppearanceLightStatusBars = light
        isAppearanceLightNavigationBars = light
    }
}
