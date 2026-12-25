package io.jeph.apollo.assistant

import android.content.Context
import androidx.annotation.DrawableRes
import io.jeph.apollo.R
import java.util.Locale

internal enum class SharingState { OFF, ASKING, ON }

/** Why the screen isn't shared, in the words of Dart. */
internal data class SharingProblem(val text: String, val canRetry: Boolean)

/** Whether the voice sees the screen in a Live call. */
internal data class SharingLook(val state: SharingState, val problem: SharingProblem? = null)

/** What the button beside the bubble says and does. */
internal data class SharingOffer(
    val label: String,
    @param:DrawableRes val icon: Int,
    val gesture: BubbleGesture?
)

internal fun Map<String, Any?>.sharingLook() = SharingLook(
    state = SharingState.valueOf((getValue("state") as String).uppercase(Locale.ROOT)),
    problem = (getValue("problem") as String?)?.let {
        SharingProblem(it, canRetry = getValue("canRetry") as Boolean)
    }
)

/** Null while Android asks the user. */
internal fun SharingLook.offer(context: Context) = when (state) {
    SharingState.OFF -> SharingOffer(
        context.getString(R.string.live_share_screen),
        R.drawable.ic_share_screen,
        BubbleGesture.SHARE_SCREEN
    )

    SharingState.ASKING -> null

    SharingState.ON -> SharingOffer(
        context.getString(R.string.live_stop_sharing),
        R.drawable.ic_stop_sharing,
        BubbleGesture.STOP_SHARING
    )
}

internal fun SharingProblem.offer() = SharingOffer(
    text,
    R.drawable.ic_share_screen,
    BubbleGesture.SHARE_SCREEN.takeIf { canRetry }
)
