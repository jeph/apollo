package io.jeph.apollo.assistant

import android.content.Context
import android.content.res.Configuration
import android.view.ContextThemeWrapper
import io.jeph.apollo.R
import io.jeph.apollo.assistant.orb.BubbleLook

/** What is beside the bubble in a Live call: a question of Hermes, or buttons. */
internal class BubbleSide(
    private val context: Context,
    onApproval: (approval: String, choice: String) -> Unit,
    onGesture: (BubbleGesture) -> Unit,
    private val onChanged: () -> Unit
) {
    private val card = ApprovalCard(context, onApproval) { onGesture(BubbleGesture.OPEN_CHAT) }
    private val buttons = SideButtons(context, onGesture, ::close)
    private val open = OpenSide()
    val windows get() = listOfNotNull(card.window, buttons.window)

    fun show(look: AssistantLook, live: BubbleLook, spot: CardSpot) {
        val dark = look.appearance.isDark(context.resources.configuration)
        val content = open.follow(look.sharing, look.approval?.id)
        when (content) {
            SideContent.BUTTONS -> {
                val choices = listOfNotNull(
                    chatButton(context, look.isChatOn),
                    live.muteButton(context),
                    look.sharing?.button(context),
                    hangUpButton(context)
                )
                buttons.show(choices, leavesByItself = false, dark, spot)
            }

            SideContent.PROBLEM -> {
                val problem = listOfNotNull(look.sharing?.problem?.button())
                buttons.show(problem, leavesByItself = true, dark, spot)
            }

            SideContent.QUESTION -> buttons.hide()

            null -> buttons.fold()
        }
        val question = look.approval?.takeIf { content == SideContent.QUESTION }
        if (question == null) card.hide() else card.show(question, dark, spot)
    }

    fun toggleButtons() {
        open.toggleButtons()
        onChanged()
    }

    /** Whether the touch that began at [downTime] has already closed the buttons. */
    fun wasClosedBy(downTime: Long) = buttons.closedBy == downTime

    private fun close() {
        open.close()
        onChanged()
    }

    fun hide() {
        open.close()
        card.hide()
        buttons.hide()
    }
}

internal fun Context.themed(dark: Boolean): ContextThemeWrapper {
    val night = if (dark) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
    return ContextThemeWrapper(this, R.style.NormalTheme).apply {
        applyOverrideConfiguration(Configuration().apply { uiMode = night })
    }
}
