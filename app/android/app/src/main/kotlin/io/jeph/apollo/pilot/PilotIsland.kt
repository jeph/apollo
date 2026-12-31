package io.jeph.apollo.pilot

import android.content.Context
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.View
import android.widget.LinearLayout
import android.widget.LinearLayout.LayoutParams
import android.widget.TextView
import io.jeph.apollo.R
import io.jeph.apollo.overlay.useAppFont

private const val CAMERA_DP = 32
private const val PADDING_DP = 12
private const val TEXT_SP = 13f
private val GROUND = 0xf0181825.toInt()
private val STOP_COLOR = 0xfff38ba8.toInt()

/** Lies around the camera in the status bar, where it hides nothing of an app from Skydive. */
internal class PilotIsland(private val context: Context, height: Int, onStop: () -> Unit) {
    private val density = context.resources.displayMetrics.density
    val view = LinearLayout(context).apply {
        gravity = Gravity.CENTER_VERTICAL
        background = GradientDrawable().apply {
            setColor(GROUND)
            cornerRadius = height / 2f
        }
        addView(label(R.string.pilot_name, Color.WHITE), LayoutParams.WRAP_CONTENT, height)
        addView(View(context), (CAMERA_DP * density).toInt(), 1)
        val stop = label(R.string.pilot_stop, STOP_COLOR)
        stop.contentDescription = context.getString(R.string.pilot_stop_label)
        stop.setOnClickListener { onStop() }
        addView(stop, LayoutParams.WRAP_CONTENT, height)
    }

    private fun label(text: Int, color: Int) = TextView(context).apply {
        useAppFont("SemiBold")
        setText(text)
        setTextColor(color)
        textSize = TEXT_SP
        gravity = Gravity.CENTER
        val padding = (PADDING_DP * density).toInt()
        setPadding(padding, 0, padding, 0)
    }
}
