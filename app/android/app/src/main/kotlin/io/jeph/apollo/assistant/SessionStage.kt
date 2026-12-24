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
import androidx.core.os.bundleOf
import androidx.core.view.doOnAttach
import io.jeph.apollo.overlay.SAFE_AREA
import io.jeph.apollo.overlay.afterFrame
import kotlin.concurrent.thread

private const val CAPTURE = "capture"

// Android outlines the screen while an assistant reads it.
private const val OUTLINE_DP = 8

// Drawing this many frames needs the buffer of the first one back, so it must have been shown.
internal const val LATCHING_FRAMES = 5

internal fun captureArguments() = bundleOf(CAPTURE to true)

internal val Bundle?.isCapture get() = this?.getBoolean(CAPTURE) == true

@RequiresApi(Build.VERSION_CODES.S)
internal abstract class SessionStage(private val session: VoiceInteractionSession) :
    CaptureStage<Bitmap> {
    private val main = Handler(Looper.getMainLooper())
    private val windows =
        requireNotNull(session.context.getSystemService(WindowManager::class.java))

    override fun requestFrame() =
        session.show(captureArguments(), SHOW_WITH_ASSIST or SHOW_WITH_SCREENSHOT)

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

    override fun appLabel(packageName: String): String? {
        val packages = session.context.packageManager
        return try {
            packages.getApplicationLabel(packages.getApplicationInfo(packageName, 0)).toString()
        } catch (_: PackageManager.NameNotFoundException) {
            null
        }
    }
}

@RequiresApi(Build.VERSION_CODES.S)
internal class SheetStage(private val session: VoiceInteractionSession) : SessionStage(session) {
    private var keyboard: KeyboardFade? = null

    override fun hideApollo(onHidden: () -> Unit) {
        keyboard = KeyboardFade { session.content.hideFromScreen(onHidden) }
            .also { it.hide(session.content) }
    }

    override fun showApollo() {
        keyboard?.show()
        keyboard = null
        session.content.alpha = 1f
    }

    override fun onFinished() = Unit
}

@RequiresApi(Build.VERSION_CODES.S)
internal class LookStage(
    private val session: VoiceInteractionSession,
    private val bubbles: () -> List<View>,
    private val onLookOver: () -> Unit
) : SessionStage(session) {
    private var hidden: List<View>? = null

    override fun hideApollo(onHidden: () -> Unit) {
        val views = bubbles()
        hidden = views
        // Android 17 only gives pictures to a session that has drawn, and it does not mind that
        // this one is transparent. The bubbles stay up until then.
        session.content.afterFrames(1) {
            // Right after the sheet closed, its orb still sits where the bubble is.
            if (hidden === views) (views + session.content).hideFromScreen(onHidden)
        }
    }

    override fun showApollo() {
        hidden?.plus(bubbles())?.forEach { it.alpha = 1f }
        hidden = null
    }

    override fun onFinished() = onLookOver()
}

@RequiresApi(Build.VERSION_CODES.S)
private fun List<View>.hideFromScreen(onHidden: () -> Unit) {
    var left = size
    forEach { view ->
        view.hideFromScreen {
            left--
            if (left == 0) onHidden()
        }
    }
}

@RequiresApi(Build.VERSION_CODES.S)
private fun View.hideFromScreen(onHidden: () -> Unit) {
    alpha = 0f
    rootView.invalidate()
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
        afterFrames(LATCHING_FRAMES, onHidden)
        return
    }
    val commit = SurfaceControl.Transaction()
        .addTransactionCommittedListener(context.mainExecutor) { onHidden() }
    doOnAttach { it.rootSurfaceControl?.applyTransactionOnDraw(commit) }
}

@get:RequiresApi(Build.VERSION_CODES.S)
internal val VoiceInteractionSession.content: View
    get() = window.findViewById(android.R.id.content)

internal fun View.afterFrames(count: Int, action: () -> Unit) {
    rootView.invalidate()
    afterFrame { if (count == 1) action() else afterFrames(count - 1, action) }
}
