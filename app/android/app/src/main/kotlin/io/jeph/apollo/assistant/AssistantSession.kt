package io.jeph.apollo.assistant

import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.os.Build
import android.os.Bundle
import android.service.voice.VoiceInteractionSession
import androidx.annotation.RequiresApi
import io.jeph.apollo.R
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.coverCutout

internal const val RESUME = "resume"

@RequiresApi(Build.VERSION_CODES.S)
internal class AssistantSession(context: Context, private val app: ApolloApplication) :
    VoiceInteractionSession(context) {
    private val host = app.assistant
    private val keyguard = requireNotNull(context.getSystemService(KeyguardManager::class.java))
    private val captures = AssistantCaptures(SessionStage(this))

    init {
        setTheme(R.style.AssistantTheme)
    }

    override fun onPrepareShow(args: Bundle?, showFlags: Int) {
        if (args.isCapture) return
        setUiEnabled(!host.inApp && !keyguard.isDeviceLocked)
    }

    override fun onShow(args: Bundle?, showFlags: Int) = when {
        args.isCapture -> continueCapture(showFlags)

        host.inApp -> {
            host.openings.requestedInApp()
            hide()
        }

        keyguard.isDeviceLocked -> hide()

        else -> {
            val sheet = host.sheet ?: createSheet()
            sheet.open(resume = args?.getBoolean(RESUME) == true)
        }
    }

    private fun continueCapture(showFlags: Int) {
        when {
            host.openings.open ->
                captures.onShown(allowed = showFlags and SHOW_WITH_SCREENSHOT != 0)

            host.sheet?.visible != true -> hide()
        }
    }

    private fun createSheet(): AssistantSheet {
        val panel = requireNotNull(window.window)
        panel.attributes = panel.attributes.apply { coverCutout() }
        return AssistantSheet(app, this, panel, captures).also {
            host.sheet = it
            setContentView(it.container)
        }
    }

    override fun onHandleAssist(state: AssistState) {
        if (state.index > 0) return
        captures.onApp(state.assistData?.getString(Intent.EXTRA_ASSIST_PACKAGE))
    }

    override fun onHandleScreenshot(screenshot: Bitmap?) = captures.onFrame(screenshot)

    override fun onBackPressed() {
        host.sheet?.back()
    }

    override fun onCloseSystemDialogs() {
        host.sheet?.hide()
    }

    override fun onHide() {
        host.sheet?.close()
    }

    override fun onDestroy() {
        host.sheet?.dispose()
        app.releaseEngine()
    }
}
