package io.jeph.apollo.pilot

import android.content.Context
import android.graphics.Canvas
import android.view.View
import io.jeph.apollo.overlay.FrameLoop

private const val FRAMES_PER_SECOND = 60

/** Shows on the screen that Skydive does something. */
internal interface Magic {
    fun cast()

    /** Draws where it is on the display. Returns whether there is more to come. */
    fun draw(canvas: Canvas): Boolean
}

/**
 * Covers the whole display and lets all touches through. Pip's own window doesn't, so his wand
 * would keep both the user and Skydive from what is beside him.
 */
internal class WandView(context: Context) : View(context) {
    lateinit var magic: Magic
    private val frames = FrameLoop(this)

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
    }

    fun cast() {
        if (!frames.isAnimated || frames.isSaving) return
        magic.cast()
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        if (magic.draw(canvas)) frames.next(FRAMES_PER_SECOND)
    }
}
