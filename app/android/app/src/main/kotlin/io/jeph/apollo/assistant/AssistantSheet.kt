package io.jeph.apollo.assistant

import android.content.Intent
import android.net.Uri
import android.service.voice.VoiceInteractionSession
import io.jeph.apollo.attachments.failed
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.FlutterPanel
import io.jeph.apollo.overlay.HomeSwipeLayout
import io.jeph.apollo.overlay.OverlayHost
import io.jeph.apollo.overlay.openLink

private class SheetPrompt(val intent: Intent, val onClosed: (available: Boolean) -> Unit) {
    var activity: AssistantPromptActivity? = null
}

internal class AssistantSheet(
    app: ApolloApplication,
    private val session: VoiceInteractionSession
) {
    private val assistant = app.assistant
    private val context = session.context
    private val flutter =
        FlutterPanel(app, context, requestStorage = { it.failed() }, dismiss = ::hide)
    private val bubbles =
        OverlayHost(context, app.overlayPreferences, flutter.engine.dartExecutor.binaryMessenger)
    private var prompt: SheetPrompt? = null
    val container = object : HomeSwipeLayout(context) {
        override fun onHomeSwipe() = hide()
    }

    init {
        container.addView(flutter.surface)
    }

    fun open(resume: Boolean) {
        if (assistant.openings.open) {
            endPrompt()
        } else {
            flutter.attach()
            // An open sheet stays resumed when a capture or system prompt takes window focus.
            flutter.focusChanged(focused = true)
            flutter.resume()
        }
        assistant.openings.opened(resume)
    }

    fun hide() = session.hide()

    fun back() {
        if (assistant.openings.heard) flutter.engine.navigationChannel.popRoute() else hide()
    }

    fun launch(uri: Uri): Boolean {
        val opened = context.openLink(uri)
        if (opened) hide()
        return opened
    }

    fun ask(intent: Intent, onClosed: (available: Boolean) -> Unit) {
        endPrompt()
        prompt = SheetPrompt(intent, onClosed)
        context.startActivity(
            Intent(context, AssistantPromptActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)
        )
    }

    fun showPrompt(activity: AssistantPromptActivity): Boolean {
        val request = prompt?.takeIf { it.activity == null } ?: return false
        request.activity = activity
        // Android draws the session above every activity, including its own prompts.
        session.window.hide()
        activity.prompts.show(request.intent, ::endPrompt)
        return true
    }

    private fun endPrompt(available: Boolean = true) {
        val request = prompt ?: return
        prompt = null
        request.activity?.finishAndRemoveTask()
        if (assistant.openings.open) session.window.show()
        request.onClosed(available)
    }

    fun close() {
        if (!assistant.openings.open) return
        assistant.openings.closed()
        endPrompt()
        flutter.detach()
    }

    fun dispose() {
        if (assistant.openings.open) hide()
        close()
        bubbles.dispose()
        flutter.dispose()
        assistant.sheet = null
    }
}
