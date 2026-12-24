package io.jeph.apollo.assistant

import android.content.Intent
import android.service.voice.VoiceInteractionSession

private class SheetPrompt(val intent: Intent, val onClosed: (prompts: AssistantPrompts?) -> Unit) {
    var activity: AssistantPromptActivity? = null
}

internal class SheetPrompts(
    private val session: VoiceInteractionSession,
    private val sheetOpen: () -> Boolean
) {
    private var prompt: SheetPrompt? = null
    val showing get() = prompt?.activity != null

    fun ask(intent: Intent, onClosed: (prompts: AssistantPrompts?) -> Unit) {
        end()
        prompt = SheetPrompt(intent, onClosed)
        session.context.startActivity(
            Intent(session.context, AssistantPromptActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)
        )
    }

    fun show(activity: AssistantPromptActivity): Boolean {
        val request = prompt?.takeIf { it.activity == null } ?: return false
        request.activity = activity
        // Android draws the session above every activity, including its own prompts.
        session.window.hide()
        activity.prompts.show(request.intent, ::end)
        return true
    }

    fun end(prompts: AssistantPrompts? = prompt?.activity?.prompts) {
        val request = prompt ?: return
        prompt = null
        request.activity?.finishAndRemoveTask()
        if (sheetOpen()) session.window.show()
        request.onClosed(prompts)
    }
}
