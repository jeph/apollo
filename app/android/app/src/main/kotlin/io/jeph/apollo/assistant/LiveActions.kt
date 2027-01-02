package io.jeph.apollo.assistant

import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction

internal fun AccessibilityNodeInfo.nameLiveActions(call: CallSide) {
    replaceAction(AccessibilityNodeInfo.ACTION_CLICK, call.tap)
    replaceAction(AccessibilityNodeInfo.ACTION_DISMISS, call.drop)
    call.buttons.forEach { addAction(AccessibilityAction(it.kind.action, it.label)) }
}

private fun AccessibilityNodeInfo.replaceAction(id: Int, label: String) {
    actionList.filter { it.id == id }.forEach(::removeAction)
    addAction(AccessibilityAction(id, label))
}
