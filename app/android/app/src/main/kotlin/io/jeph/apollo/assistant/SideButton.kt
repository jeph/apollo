package io.jeph.apollo.assistant

import android.content.Context
import androidx.annotation.ColorRes
import androidx.annotation.DrawableRes
import io.jeph.apollo.R
import io.jeph.apollo.assistant.orb.BubbleLook

/** A button beside the bubble. Without [showsLabel], only TalkBack gets to know the label. */
internal data class SideButton(
    val label: String,
    @param:DrawableRes val icon: Int,
    val gesture: BubbleGesture?,
    @param:ColorRes val tint: Int = R.color.live_icon,
    val isOn: Boolean = false,
    val showsLabel: Boolean = false
)

internal fun chatButton(context: Context, isOn: Boolean) = SideButton(
    context.getString(if (isOn) R.string.live_chat_off else R.string.live_chat),
    R.drawable.ic_chat,
    BubbleGesture.TOGGLE_CHAT,
    isOn = isOn
)

/** The icon is the one of what is on now. A tap also takes the sound back from something else. */
internal fun BubbleLook.muteButton(context: Context) = SideButton(
    context.getString(if (isQuiet) R.string.live_unmute else R.string.live_mute),
    if (isQuiet) R.drawable.ic_microphone_off else R.drawable.ic_microphone,
    BubbleGesture.TOGGLE_MUTE,
    isOn = isQuiet
)

/** Null while Android asks the user. */
internal fun SharingLook.button(context: Context) = when (state) {
    SharingState.OFF -> SideButton(
        context.getString(R.string.live_share_screen),
        R.drawable.ic_share_screen,
        BubbleGesture.SHARE_SCREEN
    )

    SharingState.ASKING -> null

    SharingState.ON -> SideButton(
        context.getString(R.string.live_stop_sharing),
        R.drawable.ic_stop_sharing,
        BubbleGesture.STOP_SHARING,
        isOn = true
    )
}

internal fun hangUpButton(context: Context) = SideButton(
    context.getString(R.string.live_hang_up),
    R.drawable.ic_hang_up,
    BubbleGesture.HANG_UP,
    tint = R.color.assistant_alert
)

internal fun SharingProblem.button() = SideButton(
    text,
    R.drawable.ic_share_screen,
    BubbleGesture.SHARE_SCREEN.takeIf { canRetry },
    showsLabel = true
)
