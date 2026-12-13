package io.jeph.apollo.overlay

import android.os.Build
import android.view.View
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
