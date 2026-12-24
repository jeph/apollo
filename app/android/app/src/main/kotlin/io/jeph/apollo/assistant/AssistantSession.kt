package io.jeph.apollo.assistant

import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.Rect
import android.os.Build
import android.os.Bundle
import android.service.voice.VoiceInteractionSession
import android.view.WindowManager.LayoutParams
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import io.jeph.apollo.R
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.coverCutout

internal const val RESUME = "resume"
private const val GAP_EVERY_DP = 16

@RequiresApi(Build.VERSION_CODES.S)
internal class AssistantSession(context: Context, private val app: ApolloApplication) :
    VoiceInteractionSession(context) {
    private val host = app.assistant
    private val keyguard = requireNotNull(context.getSystemService(KeyguardManager::class.java))
    private val captures = host.captures
    private val panel get() = requireNotNull(window.window)
    private var target = GestureTarget.SHEET
    private val lock = SessionLock(this)
    private val look = SessionLook(this, host, lock)
    private val onScreenOff = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = hide()
    }

    init {
        setTheme(R.style.AssistantTheme)
    }

    override fun onCreate() {
        super.onCreate()
        panel.attributes = panel.attributes.apply { coverCutout() }
        ContextCompat.registerReceiver(
            context,
            onScreenOff,
            IntentFilter(Intent.ACTION_SCREEN_OFF),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
    }

    override fun onPrepareShow(args: Bundle?, showFlags: Int) {
        if (args.isCapture) return look.prepare()
        target = keyguard.phoneLock.gestureTarget(host.inApp)
        setUiEnabled(target != GestureTarget.APP)
        if (!host.openings.open) {
            captures.leaveStage()
            panel.setLayout(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)
            content.alpha = 1f
        }
        if (target != GestureTarget.SHEET) captures.close()
    }

    override fun onShow(args: Bundle?, showFlags: Int) = when {
        args.isCapture -> look.onShown(showFlags)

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

    private fun createSheet() =
        AssistantSheet(app, this, panel, SheetStage(this), onClosed = look::start)
            .also { host.sheet = it }

    override fun onComputeInsets(outInsets: Insets) {
        super.onComputeInsets(outInsets)
        if (host.sheet?.hasGaps != true) return
        val width = panel.decorView.width
        val height = panel.decorView.height
        val distance = (GAP_EVERY_DP * context.resources.displayMetrics.density).toInt()
        outInsets.touchableInsets = Insets.TOUCHABLE_INSETS_REGION
        outInsets.touchableRegion.apply {
            setEmpty()
            for (top in 1 until height step distance) {
                val _ = union(Rect(1, top, width, minOf(top + distance - 1, height)))
            }
        }
    }

    override fun onHandleAssist(state: AssistState) {
        if (state.index > 0) return
        val front = state.assistData?.getString(Intent.EXTRA_ASSIST_PACKAGE)
        val showsApollo = front == context.packageName && !host.openings.open
        if (showsApollo) captures.close() else captures.onApp(front)
    }

    override fun onHandleScreenshot(screenshot: Bitmap?) {
        if (!captures.onFrame(screenshot)) screenshot?.recycle()
    }

    override fun onBackPressed() {
        if (lock.shown) lock.leave() else host.sheet?.back()
    }

    override fun onCloseSystemDialogs() {
        if (lock.shown) lock.leave() else host.sheet?.hide()
    }

    override fun onHide() {
        lock.close()
        if (captures.staged) captures.close()
        host.sheet?.close()
    }

    override fun onDestroy() {
        context.unregisterReceiver(onScreenOff)
        lock.close()
        captures.close()
        host.sheet?.dispose()
        app.releaseEngine()
    }
}
