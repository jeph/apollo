package io.jeph.apollo.assistant

import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Insets
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.voice.VoiceInteractionSession
import android.service.voice.VoiceInteractionSession.SHOW_WITH_ASSIST
import android.service.voice.VoiceInteractionSession.SHOW_WITH_SCREENSHOT
import android.view.SurfaceControl
import android.view.View
import android.view.WindowManager
import androidx.annotation.RequiresApi
import androidx.core.view.doOnAttach
import io.jeph.apollo.overlay.SAFE_AREA
import io.jeph.apollo.overlay.afterFrame
import kotlin.concurrent.thread

private const val CAPTURE = "capture"
private const val DEADLINE_MS = 3000L

// Android outlines the screen while an assistant reads it.
private const val OUTLINE_DP = 8

// Drawing this many frames needs the buffer of the first one back, so it must have been shown.
internal const val LATCHING_FRAMES = 5

internal val Bundle?.isCapture get() = this?.getBoolean(CAPTURE) == true

@RequiresApi(Build.VERSION_CODES.S)
internal class SessionStage(private val session: VoiceInteractionSession) : CaptureStage<Bitmap> {
    private val main = Handler(Looper.getMainLooper())
    private val windows =
        requireNotNull(session.context.getSystemService(WindowManager::class.java))
    private var keyboard: KeyboardFade? = null
    private val content get() = session.window.findViewById<View>(android.R.id.content)

    override fun hideSheet(onHidden: () -> Unit) {
        keyboard = KeyboardFade { hideContent(onHidden) }.also { it.hide(content) }
    }

    private fun hideContent(onHidden: () -> Unit) {
        content.alpha = 0f
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            content.afterFrames(LATCHING_FRAMES, onHidden)
            return
        }
        val commit = SurfaceControl.Transaction()
            .addTransactionCommittedListener(session.context.mainExecutor) { onHidden() }
        content.doOnAttach { it.rootSurfaceControl?.applyTransactionOnDraw(commit) }
    }

    override fun requestFrame() = session.show(
        Bundle().apply { putBoolean(CAPTURE, true) },
        SHOW_WITH_ASSIST or SHOW_WITH_SCREENSHOT
    )

    override fun showSheet() {
        keyboard?.show()
        keyboard = null
        content.alpha = 1f
    }

    override fun encode(frame: Bitmap, onEncoded: (CapturedImage) -> Unit) {
        // The session's own window does not report the status bar.
        val bars = windows.maximumWindowMetrics.windowInsets
            .getInsetsIgnoringVisibility(SAFE_AREA)
        val outline = (OUTLINE_DP * session.context.resources.displayMetrics.density).toInt()
        val system = Insets.add(bars, Insets.of(outline, outline, outline, outline))
        thread(name = "Apollo capture") {
            val image = frame.toCapturedImage(system)
            main.post { onEncoded(image) }
        }
    }

    override fun discard(frame: Bitmap) = frame.recycle()

    override fun appLabel(packageName: String): String? {
        val packages = session.context.packageManager
        return try {
            packages.getApplicationLabel(packages.getApplicationInfo(packageName, 0)).toString()
        } catch (_: PackageManager.NameNotFoundException) {
            null
        }
    }

    override fun startDeadline(onExpired: () -> Unit) {
        main.postDelayed(onExpired, DEADLINE_MS)
    }
}

internal fun View.afterFrames(count: Int, action: () -> Unit) {
    rootView.invalidate()
    afterFrame { if (count == 1) action() else afterFrames(count - 1, action) }
}
