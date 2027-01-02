package io.jeph.apollo.assistant

import android.content.Context
import android.view.LayoutInflater
import android.view.View
import android.view.View.MeasureSpec
import android.view.ViewGroup
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.isVisible
import androidx.core.view.updateLayoutParams
import io.jeph.apollo.R
import io.jeph.apollo.overlay.useAppFont
import io.jeph.apollo.overlay.useCodeFont

private const val START_LINES = 3

/** [notWhole] says why the user can't approve here, or is null if they can. */
internal class ApprovalContent(
    context: Context,
    parent: ViewGroup,
    private val approval: LiveApproval,
    notWhole: String?,
    private val width: Int,
    onChoice: (ApprovalChoice) -> Unit,
    onOpenChat: () -> Unit
) {
    private val inflater = LayoutInflater.from(context)
    val isWhole = notWhole == null
    val view: View = inflater.inflate(R.layout.live_approval, parent, false)
    val choices: LinearLayout = view.findViewById(R.id.live_approval_choices)
    val height: Int

    init {
        ViewCompat.setAccessibilityPaneTitle(view, approval.question)
        text(R.id.live_approval_question, approval.question).apply {
            useAppFont("SemiBold")
            ViewCompat.setAccessibilityHeading(this, true)
        }
        text(R.id.live_approval_command, approval.command).apply {
            useCodeFont()
            if (!isWhole) maxLines = START_LINES
        }
        text(R.id.live_approval_details, notWhole ?: approval.reason).useAppFont("Medium")
        text(R.id.live_approval_deadline, approval.deadline).useAppFont("Medium")
        text(R.id.live_approval_error, approval.error).useAppFont("Medium")
        if (!isWhole) {
            addLine(listOf(button(approval.openChat, ChoiceStyle.PRIMARY, onOpenChat)))
        }
        approval.lines.forEach { line ->
            val choices = line.filter { isWhole || !it.needsWholeCommand }
            if (choices.isNotEmpty()) addLine(choices.map { button(it, onChoice) })
        }
        height = measure(view)
    }

    private fun text(id: Int, content: String?): TextView = view.findViewById<TextView>(id).apply {
        text = content
        isVisible = content != null
    }

    private fun addLine(buttons: List<Button>) {
        val line = LinearLayout(view.context)
        buttons.forEach(line::addView)
        choices.addView(line)
        measure(view)
        // Words that don't fit in half the width would be broken apart.
        if (buttons.size == 1 || buttons.none { it.breaksWords }) return
        line.orientation = LinearLayout.VERTICAL
        buttons.forEach { button ->
            button.updateLayoutParams<LinearLayout.LayoutParams> {
                width = LinearLayout.LayoutParams.MATCH_PARENT
                weight = 0f
            }
        }
    }

    private fun button(choice: ApprovalChoice, onChoice: (ApprovalChoice) -> Unit) =
        button(choice.label, choice.style) { onChoice(choice) }.apply {
            isEnabled = !approval.isSubmitting
            if (!isEnabled) alpha = RESTING_ALPHA
        }

    private fun button(label: String, style: ChoiceStyle, onClick: () -> Unit): Button {
        val layout = when (style) {
            ChoiceStyle.PRIMARY -> R.layout.live_approval_primary
            ChoiceStyle.SECONDARY -> R.layout.live_approval_secondary
            ChoiceStyle.DANGER -> R.layout.live_approval_danger
        }
        return (inflater.inflate(layout, choices, false) as Button).apply {
            text = label
            useAppFont("SemiBold")
            setOnClickListener { onClick() }
        }
    }

    private fun measure(view: View): Int {
        view.measure(
            MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY),
            MeasureSpec.UNSPECIFIED
        )
        return view.measuredHeight
    }
}

private val Button.breaksWords
    get() = text.split(' ').any {
        paint.measureText(it) > measuredWidth - compoundPaddingLeft - compoundPaddingRight
    }
