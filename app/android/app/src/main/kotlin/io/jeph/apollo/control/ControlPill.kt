package io.jeph.apollo.control

import android.content.Context
import android.view.View
import android.view.ViewGroup.LayoutParams
import android.widget.LinearLayout
import android.widget.TextView
import androidx.annotation.StringRes
import androidx.core.view.isVisible
import androidx.core.view.updateLayoutParams
import io.jeph.apollo.R
import io.jeph.apollo.overlay.useAppFont

internal interface ControlBarListener {
    fun onStop()

    fun onResume()
}

internal sealed interface ControlStatus {
    data class Step(val text: String) : ControlStatus

    data object Paused : ControlStatus
}

internal class ControlPill(
    context: Context,
    listener: ControlBarListener,
    @StringRes stopLabel: Int
) {
    val view = View.inflate(context, R.layout.android_control_pill, null) as LinearLayout
    private val status = view.findViewById<TextView>(R.id.android_control_status)
    private val resume = view.findViewById<TextView>(R.id.android_control_resume)
    private val stop = view.findViewById<TextView>(R.id.android_control_stop)

    init {
        listOf(status, resume, stop).forEach { it.useAppFont("SemiBold") }
        resume.setOnClickListener { listener.onResume() }
        stop.contentDescription = context.getString(stopLabel)
        stop.setOnClickListener { listener.onStop() }
    }

    fun show(shown: ControlStatus, width: Int) {
        val paused = shown is ControlStatus.Paused
        status.text = when (shown) {
            is ControlStatus.Step -> shown.text
            ControlStatus.Paused -> view.context.getString(R.string.android_control_paused)
        }
        resume.isVisible = paused
        stack(false)
        if (!paused) return
        view.measure(View.MeasureSpec.UNSPECIFIED, View.MeasureSpec.UNSPECIFIED)
        if (view.measuredWidth > width) stack(true)
    }

    private fun stack(stacked: Boolean) {
        view.orientation = if (stacked) LinearLayout.VERTICAL else LinearLayout.HORIZONTAL
        status.updateLayoutParams { width = if (stacked) LayoutParams.MATCH_PARENT else 0 }
    }
}
