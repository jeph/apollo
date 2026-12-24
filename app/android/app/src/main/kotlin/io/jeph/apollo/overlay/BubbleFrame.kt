package io.jeph.apollo.overlay

import android.os.Build
import android.view.SurfaceControl
import android.view.View
import android.window.SurfaceSyncGroup
import androidx.annotation.RequiresApi
import androidx.core.view.doOnPreDraw

internal fun View.afterFrame(action: () -> Unit) {
    doOnPreDraw {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && isHardwareAccelerated) {
            // A committed buffer may still be waiting for the next display refresh.
            viewTreeObserver.registerFrameCommitCallback { postOnAnimation(action) }
        } else {
            postOnAnimation(action)
        }
    }
}

/** Shows what [change] does to this window and the [other] one in the same frame of the screen. */
@RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
internal fun View.changeWith(other: View, change: () -> Unit, onShown: () -> Unit) {
    val frame = SurfaceSyncGroup("Apollo bubble")
    listOf(this, other).mapNotNull { it.rootSurfaceControl }.forEach { frame.add(it, null) }
    change()
    frame.addTransaction(
        SurfaceControl.Transaction()
            .addTransactionCommittedListener(context.mainExecutor) { onShown() }
    )
    frame.markSyncReady()
}
