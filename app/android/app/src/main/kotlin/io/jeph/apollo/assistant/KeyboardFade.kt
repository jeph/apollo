package io.jeph.apollo.assistant

import android.os.Build
import android.os.CancellationSignal
import android.view.View
import android.view.WindowInsets.Type
import android.view.WindowInsetsAnimationControlListener
import android.view.WindowInsetsAnimationController
import androidx.annotation.RequiresApi

@RequiresApi(Build.VERSION_CODES.S)
internal class KeyboardFade(private var onHidden: (() -> Unit)?) :
    WindowInsetsAnimationControlListener {
    private val cancellation = CancellationSignal()
    private var controller: WindowInsetsAnimationController? = null

    fun hide(content: View) {
        val insets = content.rootWindowInsets
        if (insets == null || !insets.isVisible(Type.ime())) return finishHiding()
        content.windowInsetsController
            ?.controlWindowInsetsAnimation(Type.ime(), -1, null, cancellation, this)
    }

    fun show() {
        onHidden = null
        controller?.apply {
            setInsetsAndAlpha(shownStateInsets, 1f, 1f)
            finish(true)
        }
        cancellation.cancel()
    }

    override fun onReady(ready: WindowInsetsAnimationController, types: Int) {
        controller = ready
        ready.setInsetsAndAlpha(ready.currentInsets, 0f, 1f)
        finishHiding()
    }

    override fun onFinished(finished: WindowInsetsAnimationController) {
        controller = null
    }

    override fun onCancelled(cancelled: WindowInsetsAnimationController?) {
        controller = null
        finishHiding()
    }

    private fun finishHiding() {
        val action = onHidden ?: return
        onHidden = null
        action()
    }
}
