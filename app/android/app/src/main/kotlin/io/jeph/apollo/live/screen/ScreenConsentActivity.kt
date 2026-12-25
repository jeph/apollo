package io.jeph.apollo.live.screen

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.media.projection.MediaProjectionManager
import android.os.Bundle
import androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult
import androidx.fragment.app.FragmentActivity
import io.jeph.apollo.overlay.ApolloApplication

/** Holds Android's question above other apps, because only an activity gets the answer. */
class ScreenConsentActivity : FragmentActivity() {
    private val consent get() = (application as ApolloApplication).live.consent
    private val question = registerForActivityResult(StartActivityForResult()) { result ->
        consent.answer(this, result.data?.takeIf { result.resultCode == Activity.RESULT_OK })
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!consent.show(this)) return finishAndRemoveTask()
        if (savedInstanceState != null) return
        val projections = requireNotNull(getSystemService(MediaProjectionManager::class.java))
        question.launch(projections.createScreenCaptureIntent())
    }

    override fun onDestroy() {
        if (isFinishing) consent.answer(this, null)
        super.onDestroy()
    }
}

internal class ScreenConsent(private val context: Context) : ScreenPrompt<Intent> {
    private var onAnswer: ((Intent?) -> Unit)? = null
    private var activity: ScreenConsentActivity? = null

    override fun ask(onAnswer: (Intent?) -> Unit) {
        this.onAnswer = onAnswer
        context.startActivity(
            Intent(context, ScreenConsentActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)
        )
    }

    override fun cancel() {
        onAnswer = null
        close()
    }

    fun show(activity: ScreenConsentActivity): Boolean {
        if (onAnswer == null) return false
        this.activity = activity
        return true
    }

    fun answer(from: ScreenConsentActivity, grant: Intent?) {
        if (activity !== from) return
        val callback = onAnswer
        onAnswer = null
        callback?.invoke(grant)
        close()
    }

    private fun close() {
        val shown = activity
        activity = null
        shown?.finishAndRemoveTask()
    }
}
