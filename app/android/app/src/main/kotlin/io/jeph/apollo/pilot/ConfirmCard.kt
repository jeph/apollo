package io.jeph.apollo.pilot

import android.content.Context
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.View.MeasureSpec
import android.widget.Button
import android.widget.LinearLayout
import android.widget.LinearLayout.LayoutParams
import android.widget.TextView
import androidx.core.view.updatePadding
import io.jeph.apollo.R
import io.jeph.apollo.overlay.useAppFont

private const val PADDING_DP = 20

// The panel leaves this much around itself for its shadow.
private const val SHADOW_DP = 12
private const val SHADOW_BELOW_DP = 20
private const val GAP_DP = 8
private const val BUTTON_DP = 48
private const val ELEVATION_DP = 6
private const val TITLE_SP = 17f
private const val TEXT_SP = 14f
private const val MS_PER_SECOND = 1_000

/** Lets the user stop something that Skydive is about to do and that can't be undone. */
internal class ConfirmCard(
    private val context: Context,
    confirm: SkydiveCommand.Confirm,
    onAnswer: (Boolean) -> Unit
) {
    private val density = context.resources.displayMetrics.density
    private val title = text(R.color.assistant_ink, TITLE_SP, "SemiBold").apply {
        text = confirmTitle(confirm.what)
        ellipsize = TextUtils.TruncateAt.END
    }
    private val countdown = text(R.color.assistant_ink, TEXT_SP, "Medium").apply {
        text = goesOnIn(confirm.ms / MS_PER_SECOND)
    }
    private val agree = button(CONFIRM_AGREE, true) { onAnswer(true) }
    val view = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        setBackgroundResource(R.drawable.android_control_panel)
        elevation = ELEVATION_DP * density
        val padding = ((SHADOW_DP + PADDING_DP) * density).toInt()
        setPadding(padding, padding, padding, padding)
        updatePadding(bottom = ((SHADOW_BELOW_DP + PADDING_DP) * density).toInt())
        addView(title)
        addView(countdown)
        addView(
            LinearLayout(context).apply {
                gravity = Gravity.END
                addView(button(CONFIRM_DECLINE, false) { onAnswer(false) })
                addView(agree)
            }
        )
    }

    /** Returns how high it wants to be. */
    fun measure(width: Int): Int {
        view.measure(
            MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED)
        )
        return view.measuredHeight
    }

    /** Leaves out the end of the question, and the way to agree to what nobody can read. */
    fun shorten(width: Int, height: Int): QuestionView {
        agree.visibility = View.GONE
        countdown.text = WONT_GO_ON
        val missing = measure(width) - height
        val lines = (title.measuredHeight - title.paddingBottom - missing) / title.lineHeight
        title.maxLines = lines.coerceAtLeast(1)
        return if (lines > 0) QuestionView.CUT_OFF else QuestionView.NOTHING
    }

    fun say(text: String) {
        countdown.text = text
    }

    private fun text(color: Int, sp: Float, weight: String) = TextView(context).apply {
        useAppFont(weight)
        setTextColor(context.getColor(color))
        textSize = sp
        setPadding(0, 0, 0, (GAP_DP * density).toInt())
    }

    private fun button(label: String, isMain: Boolean, onClick: () -> Unit): Button {
        val ink = if (isMain) R.color.assistant_accent_ink else R.color.assistant_ink
        val ground =
            if (isMain) R.drawable.android_control_resume else R.drawable.android_control_stop
        return Button(context, null, android.R.attr.buttonBarButtonStyle).apply {
            text = label
            textSize = TEXT_SP
            useAppFont("SemiBold")
            setTextColor(context.getColor(ink))
            isAllCaps = false
            stateListAnimator = null
            minWidth = 0
            setBackgroundResource(ground)
            gravity = Gravity.CENTER
            minHeight = (BUTTON_DP * density).toInt()
            val padding = (PADDING_DP * density).toInt()
            setPadding(padding, 0, padding, 0)
            layoutParams = LayoutParams(
                LayoutParams.WRAP_CONTENT,
                LayoutParams.WRAP_CONTENT
            ).apply {
                marginStart = (GAP_DP * density).toInt()
            }
            setOnClickListener { onClick() }
        }
    }
}
