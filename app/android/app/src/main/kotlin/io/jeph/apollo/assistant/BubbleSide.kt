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
    private var sharing: SharingLook? = null
    private var offer: SharingOffer? = null
    val windows get() = listOfNotNull(card.window, button.window)

    fun show(look: AssistantLook, spot: CardSpot) {
        if (look.sharing != sharing) offer = look.sharing?.problem?.offer()
        sharing = look.sharing
        if (look.approval == null) {
            card.hide()
            offer?.let { button.show(it, look.dark, spot) } ?: button.hide()
        } else {
            button.hide()
            card.show(look.approval, look.dark, spot)
        }
    }

    /** Whether there is something to offer. A question of Hermes comes first. */
    fun offerSharing(look: AssistantLook): Boolean {
        if (look.approval != null) return false
        offer = look.sharing?.offer(context)
        return offer != null
    }

    private fun closeOffer() {
        offer = null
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
