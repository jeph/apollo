package io.jeph.apollo.control

import android.content.Context
import android.graphics.PixelFormat
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.WindowManager.LayoutParams
import io.jeph.apollo.R
import io.jeph.apollo.assistant.onceNextFrameShows
import io.jeph.apollo.overlay.coverCutout
import io.jeph.apollo.overlay.tryToAdd
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull

/** Android may show nothing at all, for example because the screen has just been turned off. */
internal const val FRAME_TAKES_MS = 200L

/** Lies over everything while there is something to draw, and lets every touch pass. */
internal class MarkWindow(context: Context, private val windows: WindowManager) {
    private val view = MarkView(context).apply { onEmpty = { if (!isWiping) remove() } }
    private val params = LayoutParams(
        LayoutParams.MATCH_PARENT,
        LayoutParams.MATCH_PARENT,
        LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
        LayoutParams.FLAG_NOT_FOCUSABLE or
            LayoutParams.FLAG_NOT_TOUCHABLE or
            LayoutParams.FLAG_LAYOUT_IN_SCREEN or
            LayoutParams.FLAG_LAYOUT_NO_LIMITS or
            LayoutParams.FLAG_HARDWARE_ACCELERATED,
        PixelFormat.TRANSLUCENT
    ).apply {
        gravity = Gravity.TOP or Gravity.START
        title = context.getString(R.string.android_control_window)
        setFitInsetsTypes(0)
        coverCutout()
    }
    private var isAdded = false
    private var isWiping = false
    val isGlowing get() = view.isGlowing

    fun add(drawing: Drawing) {
        if (!isAdded) isAdded = windows.tryToAdd(view, params)
        if (isAdded) view.add(drawing)
    }

    /** Waits until nothing of this is on the screen any more. */
    suspend fun wipe() {
        if (!isAdded) return
        isWiping = true
        try {
            view.wipe()
            val _ = withTimeoutOrNull(FRAME_TAKES_MS) { view.awaitNextFrame() }
        } finally {
            isWiping = false
            remove()
        }
    }

    private fun remove() {
        if (!isAdded) return
        isAdded = false
        view.wipe()
        windows.removeViewImmediate(view)
    }
}

private suspend fun View.awaitNextFrame() = suspendCancellableCoroutine { waiting ->
    onceNextFrameShows { if (waiting.isActive) waiting.resume(Unit) }
}
