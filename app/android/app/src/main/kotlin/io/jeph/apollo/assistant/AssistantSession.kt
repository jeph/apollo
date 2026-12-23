package io.jeph.apollo.assistant

import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.os.Build
import android.os.Bundle
import android.service.voice.VoiceInteractionSession
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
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
    private var target = GestureTarget.SHEET
    private val lock = SessionLock(this)
    private val onScreenOff = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = hide()
    }

    init {
        setTheme(R.style.AssistantTheme)
    }

    override fun onCreate() {
        super.onCreate()
        val panel = requireNotNull(window.window)
        panel.attributes = panel.attributes.apply { coverCutout() }
        ContextCompat.registerReceiver(
            context,
            onScreenOff,
            IntentFilter(Intent.ACTION_SCREEN_OFF),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
    }

    override fun onPrepareShow(args: Bundle?, showFlags: Int) {
        if (args.isCapture) return
        target = keyguard.phoneLock.gestureTarget(host.inApp)
        setUiEnabled(target != GestureTarget.APP)
    }

    override fun onShow(args: Bundle?, showFlags: Int) = when {
        args.isCapture -> continueCapture(showFlags)

        target == GestureTarget.UNLOCK -> {
            host.sheet?.close()
            lock.ask()
        }

        target == GestureTarget.APP -> {
            host.openings.requestedInApp()
            hide()
        }

        else -> {
            lock.close()
            val sheet = host.sheet ?: createSheet()
            if (sheet.container.parent == null) setContentView(sheet.container)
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

    private fun createSheet() =
        AssistantSheet(app, this, requireNotNull(window.window), captures).also { host.sheet = it }

    override fun onHandleAssist(state: AssistState) {
        if (state.index > 0) return
        captures.onApp(state.assistData?.getString(Intent.EXTRA_ASSIST_PACKAGE))
    }

    override fun onHandleScreenshot(screenshot: Bitmap?) = captures.onFrame(screenshot)

    override fun onBackPressed() {
        if (lock.shown) lock.leave() else host.sheet?.back()
    }

    override fun onCloseSystemDialogs() {
        if (lock.shown) lock.leave() else host.sheet?.hide()
    }

    override fun onHide() {
        lock.close()
        host.sheet?.close()
    }

    override fun onDestroy() {
        context.unregisterReceiver(onScreenOff)
        lock.close()
        host.sheet?.dispose()
        app.releaseEngine()
    }
}
