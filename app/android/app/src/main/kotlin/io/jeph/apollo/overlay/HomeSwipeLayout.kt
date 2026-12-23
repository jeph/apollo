package io.jeph.apollo.overlay

import android.content.Context
import android.view.MotionEvent
import android.widget.FrameLayout
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat

internal abstract class HomeSwipeLayout(context: Context) : FrameLayout(context) {
    private var touchBeganInGestureZone = false

    abstract fun onHomeSwipe()

    // Android reports Home and Recents swipes to panels late, or never when the home screen
    // is already underneath, but cancels the touch it takes over as soon as they begin.
    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                touchBeganInGestureZone = event.y >= height - bottomGestureInset()
            }

            MotionEvent.ACTION_CANCEL -> if (touchBeganInGestureZone) onHomeSwipe()
        }
        return super.dispatchTouchEvent(event)
    }

    private fun bottomGestureInset(): Int {
        val insets = ViewCompat.getRootWindowInsets(this) ?: return 0
        return insets.getInsets(WindowInsetsCompat.Type.mandatorySystemGestures()).bottom
    }
}
