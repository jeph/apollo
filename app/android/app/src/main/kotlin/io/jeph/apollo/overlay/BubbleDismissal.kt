package io.jeph.apollo.overlay

import android.os.Bundle
import android.view.KeyEvent
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo

internal fun View.enableDismissal(label: String, dismiss: () -> Unit) {
    setOnKeyListener { _, key, event ->
        if (key != KeyEvent.KEYCODE_DEL && key != KeyEvent.KEYCODE_FORWARD_DEL) {
            return@setOnKeyListener false
        }
        if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) dismiss()
        true
    }
    accessibilityDelegate = object : View.AccessibilityDelegate() {
        override fun onInitializeAccessibilityNodeInfo(host: View, info: AccessibilityNodeInfo) {
            super.onInitializeAccessibilityNodeInfo(host, info)
            info.isDismissable = true
            info.addAction(
                AccessibilityNodeInfo.AccessibilityAction(
                    AccessibilityNodeInfo.ACTION_DISMISS,
                    label
                )
            )
        }

        override fun performAccessibilityAction(host: View, action: Int, args: Bundle?): Boolean {
            if (action != AccessibilityNodeInfo.ACTION_DISMISS) {
                return super.performAccessibilityAction(host, action, args)
            }
            dismiss()
            return true
        }
    }
}
