package io.jeph.apollo.assistant

import android.os.Bundle
import androidx.fragment.app.FragmentActivity
import io.jeph.apollo.overlay.ApolloApplication

class AssistantPromptActivity : FragmentActivity() {
    private val sheet get() = (application as ApolloApplication).assistant.sheet
    internal val prompts = AssistantPrompts(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (sheet?.prompts?.show(this) != true) finishAndRemoveTask()
    }

    override fun onStop() {
        super.onStop()
        if (!isFinishing && !prompts.leadsAway) sheet?.hide()
    }
}
