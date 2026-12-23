package io.jeph.apollo.assistant

import android.content.Context
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import io.jeph.apollo.attachments.failed
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.FlutterPanel
import io.jeph.apollo.overlay.OverlayHost

private const val DROP = 0.4f
private const val DROP_MS = 380L
private const val FADE_MS = 250L

internal class SheetCard(app: ApolloApplication, context: Context, dismiss: () -> Unit) {
    private val flutter =
        FlutterPanel(app, app.engine(), context, requestStorage = { it.failed() }, dismiss)
    private val bubbles =
        OverlayHost(context, app.overlayPreferences, flutter.engine.dartExecutor.binaryMessenger)
    val surface = flutter.surface
    private var covered = false
    private var drawn = false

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
        covered = false
        drawn = false
        // The surface keeps its last picture until Flutter draws again.
        surface.alpha = 0f
        surface.translationY = 0f
        flutter.attach()
        // An open sheet stays resumed when a capture or system prompt takes window focus.
        flutter.focusChanged(focused = true)
        flutter.resume()
    }

    // Dart renders its look only once the sheet covers the app.
    fun reveal() {
        covered = true
        show()
    }

    private fun show() {
        if (covered && drawn) surface.alpha = 1f
    }

    fun close() = flutter.detach()

    fun drop() {
        val distance = surface.height * DROP
        surface.animate().translationY(distance).setDuration(DROP_MS).start()
        surface.animate().alpha(0f).setDuration(FADE_MS).start()
    }

    fun stop() = surface.animate().cancel()

    fun back() = flutter.engine.navigationChannel.popRoute()

    fun dispose() {
        bubbles.dispose()
        flutter.dispose()
    }
}
