package io.jeph.apollo.control

import android.content.Context
import android.text.TextUtils
import android.view.View
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.isVisible
import io.jeph.apollo.R
import io.jeph.apollo.overlay.useAppFont

private const val AROUND_NAME = "\"\"?"
private const val ISOLATE = '\u2068'
private const val END_ISOLATE = '\u2069'
private const val NO_BREAK_SPACE = '\u00a0'
private val QUOTES = Regex("[\"“”„‟″]")

internal class QuestionCard(
    private val context: Context,
    question: Question,
    width: Int,
    onAnswer: (Answer) -> Unit
) {
    val view: View = View.inflate(context, R.layout.phone_control_question, null)
    private val title = view.findViewById<TextView>(R.id.phone_control_title)
    private val nameWidth: Float

    init {
        title.useAppFont("SemiBold")
        val content = view.findViewById<View>(R.id.phone_control_content)
        nameWidth = width - content.paddingLeft - content.paddingRight -
            title.paddingLeft - title.paddingRight - title.paint.measureText(AROUND_NAME)
        title.text = title(question)
        val submitted = submittedText(question)
        view.findViewById<TextView>(R.id.phone_control_text).apply {
            useAppFont("Regular")
            text = submitted
            isVisible = submitted != null
        }
        ViewCompat.setAccessibilityPaneTitle(
            view,
            listOfNotNull(title.text, submitted).joinToString(" ")
        )

        val asksForApp = question is Question.ControlApp
        val allow = button(R.id.phone_control_allow) { onAnswer(Answer.ALLOW) }
        allow.setText(
            if (asksForApp) R.string.phone_control_allow_task else R.string.phone_control_allow
        )
        button(R.id.phone_control_always) { onAnswer(Answer.ALWAYS_ALLOW) }
            .isVisible = question is Question.ControlApp && question.offersAlways
        button(R.id.phone_control_refuse) { onAnswer(Answer.REFUSE) }
    }

    private fun button(id: Int, onClick: () -> Unit) = view.findViewById<TextView>(id).apply {
        useAppFont("SemiBold")
        setOnClickListener { onClick() }
    }

    private fun title(question: Question): String {
        val app = name(question.app, R.string.phone_control_unnamed_app)
        return when (question) {
            is Question.ControlApp -> context.getString(R.string.phone_control_ask_app, app)

            is Question.TapElement -> context.getString(
                R.string.phone_control_ask_tap,
                name(question.element, R.string.phone_control_unnamed_element),
                app
            )

            is Question.PerformAction -> performTitle(question, app)

            is Question.SubmitText -> context.getString(
                when (question.text) {
                    is SubmittedText.Whole -> R.string.phone_control_ask_submit
                    is SubmittedText.Added -> R.string.phone_control_ask_submit_added
                    SubmittedText.Unknown -> R.string.phone_control_ask_submit_unknown
                },
                app
            )
        }
    }

    private fun submittedText(question: Question): String? {
        val text = when (val submitted = (question as? Question.SubmitText)?.text) {
            is SubmittedText.Whole -> submitted.text
            is SubmittedText.Added -> submitted.text
            SubmittedText.Unknown, null -> return null
        }
        val excerpt = plainExcerpt(text)
            .ifEmpty { context.getString(R.string.phone_control_no_visible_text) }
        return context.getString(
            R.string.phone_control_submitted_text,
            isolated(excerpt.replace(QUOTES, "'"))
        )
    }

    private fun performTitle(question: Question.PerformAction, app: String): String {
        // The action may take several lines, as the user has to see all of what they allow.
        val action = isolated(label(question.action, R.string.phone_control_unnamed_element))
        val element = question.element?.takeIf { plainLabel(it).isNotEmpty() }
            ?: return context.getString(R.string.phone_control_ask_perform, action, app)
        return context.getString(
            R.string.phone_control_ask_perform_on,
            action,
            name(element, R.string.phone_control_unnamed_element),
            app
        )
    }

    // Names could otherwise push the rest of the question away, or pretend to be part of it.
    private fun name(untrusted: String, unnamed: Int): String {
        val label = label(untrusted, unnamed).replace(' ', NO_BREAK_SPACE)
        return isolated(
            TextUtils.ellipsize(label, title.paint, nameWidth, TextUtils.TruncateAt.END)
        )
    }

    private fun label(untrusted: String, unnamed: Int) =
        plainLabel(untrusted).ifEmpty { context.getString(unnamed) }.replace(QUOTES, "'")

    private fun isolated(label: CharSequence) = "$ISOLATE$label$END_ISOLATE"
}
