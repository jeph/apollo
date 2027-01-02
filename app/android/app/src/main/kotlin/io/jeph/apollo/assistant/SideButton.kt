package io.jeph.apollo.assistant

import androidx.annotation.ColorRes
import androidx.annotation.DrawableRes
import androidx.annotation.IdRes
import io.jeph.apollo.R

/** The icon is the one of what is on now. */
internal enum class SideButtonKind(
    val gesture: BubbleGesture,
    /** For TalkBack, at the bubble itself. */
    @param:IdRes val action: Int,
    @param:DrawableRes val icon: Int,
    @param:DrawableRes val iconOn: Int = icon,
    @param:ColorRes val tint: Int = R.color.live_icon
) {
    CHAT(BubbleGesture.TOGGLE_CHAT, R.id.toggle_chat, R.drawable.ic_chat),
    MUTE(
        BubbleGesture.TOGGLE_MUTE,
        R.id.toggle_mute,
        R.drawable.ic_microphone,
        iconOn = R.drawable.ic_microphone_off
    ),
    HANG_UP(
        BubbleGesture.HANG_UP,
        R.id.hang_up,
        R.drawable.ic_hang_up,
        tint = R.color.assistant_alert
    )
}

/** A button beside the bubble. Only TalkBack gets to know the [label]. */
internal data class SideButton(val kind: SideButtonKind, val label: String, val isOn: Boolean) {
    val icon get() = if (isOn) kind.iconOn else kind.icon
}

/**
 * The buttons of a Live call, the first of them closest to the bubble, and what TalkBack says of a
 * [tap] on the bubble and of its [drop] on the X, all in the words of Dart.
 */
internal data class CallSide(val buttons: List<SideButton>, val tap: String, val drop: String)

internal fun Map<String, Any>.callSide() = CallSide(
    buttons = (getValue("buttons") as List<*>).map { sideButton(it as Map<*, *>) },
    tap = getValue("tap") as String,
    drop = getValue("drop") as String
)

private fun sideButton(button: Map<*, *>) = SideButton(
    kind = SideButtonKind.entries.first { it.gesture.wireName == button["gesture"] },
    label = button["label"] as String,
    isOn = button["isOn"] as Boolean
)
