package io.jeph.apollo.assistant

import android.content.Context
import android.view.animation.DecelerateInterpolator
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import io.jeph.apollo.assistant.orb.OrbTile
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.FlutterPanel
import io.jeph.apollo.overlay.OverlayHost

private const val DROP = 0.4f
private const val DROP_MS = 260L
private const val FADE_MS = 180L

/** What Flutter draws of the sheet, and the bubble in it. */
internal interface SheetPicture {
    val bubble: OrbTile

    /** Whether Flutter's pictures are on the screen. */
    val shown: Boolean

    /** Until Dart asks for this, it may still draw the app. */
    fun reveal(onShown: () -> Unit)
}

internal class SheetCard(
    app: ApolloApplication,
    context: Context,
    picker: SheetPicker,
    dismiss: () -> Unit
) : SheetPicture {
    private val flutter =
        FlutterPanel(
            app,
            app.engine(),
            context,
            opensWithKeyboard = true,
            dismiss
        )
    private val chatBubbles =
        OverlayHost(
            context,
            app.overlayPreferences,
            flutter.engine.dartExecutor.binaryMessenger,
            onAction = { call, reply -> picker.handle(flutter.engine, call, reply) }
        )
    val surface = flutter.surface
    override val bubble = OrbTile(context, flutter.engine.renderer, app.assistant.orb)
    private var onReady: (() -> Unit)? = null
    private var drawn = false

    override var shown = false
        private set

    init {
        surface.addOnFirstFrameRenderedListener(object : FlutterUiDisplayListener {
            override fun onFlutterUiDisplayed() {
                drawn = true
                show()
            }

            override fun onFlutterUiNoLongerDisplayed() = Unit
        })
    }

    fun open() {
        stop()
        onReady = null
        drawn = false
        shown = false
        // The surface keeps its last picture until Flutter draws again.
        surface.alpha = 0f
        surface.translationY = 0f
        // Android tells a late child its insets a frame too late. Flutter also forgets that the
        // keyboard went away while the sheet closed, and would leave room for it.
        surface.rootWindowInsets?.let(surface::dispatchApplyWindowInsets)
        flutter.attach()
        // An open sheet stays resumed when a capture or system prompt takes window focus.
        flutter.focusChanged(focused = true)
        flutter.resume()
    }

    override fun reveal(onShown: () -> Unit) {
        onReady = onShown
        show()
    }

    private fun show() {
        val onShown = onReady?.takeIf { drawn } ?: return
        onReady = null
        surface.alpha = 1f
        shown = true
        onShown()
    }

    fun close() = flutter.detach()

    fun drop(onEnd: () -> Unit) {
        val distance = surface.height * DROP
        surface.animate()
            .translationY(distance)
            .setInterpolator(DecelerateInterpolator())
            .setDuration(DROP_MS)
            .withEndAction(onEnd)
            .start()
        surface.animate().alpha(0f).setDuration(FADE_MS).start()
    }

    fun stop() = surface.animate().cancel()

    fun back() = flutter.engine.navigationChannel.popRoute()

    fun dispose() {
        bubble.release()
        chatBubbles.dispose()
        flutter.dispose()
    }
}
