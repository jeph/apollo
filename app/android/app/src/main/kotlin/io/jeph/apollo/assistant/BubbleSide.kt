package io.jeph.apollo.assistant

import android.content.Context
import android.content.res.Configuration
import android.view.ContextThemeWrapper
import io.jeph.apollo.R

/** What is beside the bubble in a Live call: a question of Hermes, or the button for sharing. */
internal class BubbleSide(
    private val context: Context,
    onApproval: (approval: String, choice: String) -> Unit,
    onGesture: (BubbleGesture) -> Unit
) {
    private val card = ApprovalCard(context, onApproval) { onGesture(BubbleGesture.DOUBLE_TAP) }
    private val button = SharingButton(context, onGesture, ::closeOffer)
    private val offer = OpenOffer()
    val windows get() = listOfNotNull(card.window, button.window)

    fun show(look: AssistantLook, spot: CardSpot) {
        val open = offer.follow(look.sharing, isHermesAsking = look.approval != null)
        val dark = look.appearance.isDark(context.resources.configuration)
        if (open == null) button.hide() else button.show(open, dark, spot)
        if (look.approval == null) card.hide() else card.show(look.approval, dark, spot)
    }

    /** Whether there is something to offer. A question of Hermes comes first. */
    fun offerSharing(look: AssistantLook): Boolean {
        val next = look.sharing?.takeIf { look.approval == null }?.offer(context) ?: return false
        offer.open(next)
        return true
    }

    private fun closeOffer() {
        offer.close()
        button.hide()
    }

    fun hide() {
        card.hide()
        closeOffer()
    }
}

internal fun Context.themed(dark: Boolean): ContextThemeWrapper {
    val night = if (dark) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
    return ContextThemeWrapper(this, R.style.NormalTheme).apply {
        applyOverrideConfiguration(Configuration().apply { uiMode = night })
    }
}
