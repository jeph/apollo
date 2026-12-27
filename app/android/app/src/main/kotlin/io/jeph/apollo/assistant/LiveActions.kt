package io.jeph.apollo.assistant

import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction
import io.jeph.apollo.R
import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook

internal fun liveDescription(agentName: String, live: BubbleLook, sharing: SharingLook?) =
    buildString {
        append("$agentName Live")
        when (live.look) {
            LiveLook.RESTING -> Unit
            LiveLook.LISTENING -> append(", listening")
            LiveLook.TALKING -> append(", talking")
            LiveLook.RESULT_NEXT -> append(", has a result")
        }
        if (live.isMuted) append(", muted")
        if (live.isOnHold) append(", on hold")
        if (live.isHermesWorking) append(", Hermes is working")
        if (sharing?.state == SharingState.ON) append(", sees your screen")
    }

internal fun AccessibilityNodeInfo.nameLiveActions(
    chat: SideButton,
    mute: SideButton,
    sharing: SideButton?,
    hangUp: SideButton
) {
    replaceAction(
        AccessibilityNodeInfo.ACTION_CLICK,
        if (chat.isOn) "Open chat" else "Show or hide buttons"
    )
    replaceAction(AccessibilityNodeInfo.ACTION_DISMISS, "Hang up and remove bubble")
    addAction(AccessibilityAction(R.id.toggle_chat, chat.label))
    addAction(AccessibilityAction(R.id.toggle_mute, mute.label))
    sharing?.let { addAction(AccessibilityAction(R.id.toggle_sharing, it.label)) }
    addAction(AccessibilityAction(R.id.hang_up, hangUp.label))
}

private fun AccessibilityNodeInfo.replaceAction(id: Int, label: String) {
    actionList.filter { it.id == id }.forEach(::removeAction)
    addAction(AccessibilityAction(id, label))
}
