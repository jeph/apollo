package io.jeph.apollo.assistant

import android.app.KeyguardManager
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.service.voice.VoiceInteractionSession
import io.jeph.apollo.R
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.coverCutout

internal const val RESUME = "resume"

internal class AssistantSession(context: Context, private val app: ApolloApplication) :
    VoiceInteractionSession(context) {
    private val host = app.assistant
    private val keyguard = requireNotNull(context.getSystemService(KeyguardManager::class.java))

    init {
        setTheme(R.style.AssistantTheme)
    }

    override fun onPrepareShow(args: Bundle?, showFlags: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            setUiEnabled(!host.inApp && !keyguard.isDeviceLocked)
        }
    }

    override fun onShow(args: Bundle?, showFlags: Int) {
        if (host.inApp) {
            host.openings.requestedInApp()
            hide()
            return
        }
        if (keyguard.isDeviceLocked) {
            hide()
            return
        }
        val sheet = host.sheet ?: createSheet()
        sheet.open(resume = args?.getBoolean(RESUME) == true)
    }

    private fun createSheet(): AssistantSheet {
        val panel = requireNotNull(window.window)
        panel.attributes = panel.attributes.apply { coverCutout() }
        return AssistantSheet(app, this, panel).also {
            host.sheet = it
            setContentView(it.container)
        }
    }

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
