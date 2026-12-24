package io.jeph.apollo.control

import android.os.Build
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction
import androidx.core.view.accessibility.AccessibilityNodeInfoCompat

private const val WEB_ROLE = "AccessibilityNodeInfo.chromeRole"
private const val PACKAGE_SHIFT = 24
private const val ANDROID_PACKAGE = 1

private val standardActions = mapOf(
    AccessibilityAction.ACTION_LONG_CLICK.id to ActionKind.LONG_CLICK,
    AccessibilityAction.ACTION_EXPAND.id to ActionKind.EXPAND,
    AccessibilityAction.ACTION_COLLAPSE.id to ActionKind.COLLAPSE,
    AccessibilityAction.ACTION_DISMISS.id to ActionKind.DISMISS,
    AccessibilityAction.ACTION_COPY.id to ActionKind.COPY,
    AccessibilityAction.ACTION_CUT.id to ActionKind.CUT,
    AccessibilityAction.ACTION_PASTE.id to ActionKind.PASTE,
    AccessibilityAction.ACTION_SET_PROGRESS.id to ActionKind.SET_VALUE
)

private val directionalScrolls = mapOf(
    ScrollDirection.UP to AccessibilityAction.ACTION_SCROLL_UP.id,
    ScrollDirection.DOWN to AccessibilityAction.ACTION_SCROLL_DOWN.id,
    ScrollDirection.LEFT to AccessibilityAction.ACTION_SCROLL_LEFT.id,
    ScrollDirection.RIGHT to AccessibilityAction.ACTION_SCROLL_RIGHT.id
)
private val vertically = ScrollDirection.UP to ScrollDirection.DOWN
private val horizontally = ScrollDirection.LEFT to ScrollDirection.RIGHT

internal fun AccessibilityNodeInfo.toScreenNode(
    bounds: ScreenArea,
    children: List<ScreenNode>
): ScreenNode {
    val info = AccessibilityNodeInfoCompat.wrap(this)
    val hidesText = isPassword || isPasswordInput(inputType)
    return ScreenNode(
        key = this,
        bounds = bounds,
        packageName = packageName?.toString(),
        className = className?.toString(),
        roleNames = listOfNotNull(
            extras.getCharSequence(WEB_ROLE)?.toString(),
            info.roleDescription?.toString()
        ),
        text = if (hidesText) null else text?.toString(),
        contentDescription = contentDescription?.toString(),
        hint = info.hintText?.toString(),
        labelledBy = info.labeledBy?.let { it.text ?: it.contentDescription }?.toString(),
        paneTitle = info.paneTitle?.toString(),
        stateDescription = info.stateDescription?.toString(),
        checked = info.checkedState(),
        range = rangeInfo?.let { ValueRange(it.current, it.min, it.max) },
        isClickable = isClickable && !isSelectableText(),
        isScrollable = isScrollable,
        isEditable = isEditable,
        isPassword = hidesText,
        isShowingHint = info.isShowingHintText,
        isEnabled = isEnabled,
        isSelected = isSelected || collectionItemInfo?.isSelected == true,
        isFocused = isFocused,
        selectionStart = textSelectionStart,
        selectionEnd = textSelectionEnd,
        isHeading = info.isHeading,
        isCollection = collectionInfo != null,
        isCollectionItem = collectionItemInfo != null,
        itemPosition = collectionItemInfo?.let { ItemPosition(it.rowIndex, it.columnIndex) },
        actions = actionList.mapNotNull { it.toNodeAction() },
        clickLabel = actionList.find { it.id == AccessibilityAction.ACTION_CLICK.id }
            ?.label?.toString(),
        scrolls = scrolls(),
        children = children
    )
}

private fun AccessibilityNodeInfo.isSelectableText(): Boolean =
    Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && isTextSelectable &&
        className == "android.widget.TextView"

private fun AccessibilityNodeInfoCompat.checkedState(): CheckedState? = when {
    !isCheckable -> null
    isPartlyChecked() -> CheckedState.PARTIAL
    isChecked -> CheckedState.ON
    else -> CheckedState.OFF
}

private fun AccessibilityNodeInfoCompat.isPartlyChecked(): Boolean =
    Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA &&
        unwrap().checked == AccessibilityNodeInfo.CHECKED_STATE_PARTIAL

private fun AccessibilityNodeInfo.scrolls(): Map<ScrollDirection, Int> {
    val offered = actionList.mapTo(HashSet()) { it.id }
    val (backward, forward) = when {
        collectionInfo == null -> null to null
        collectionInfo.rowCount > 1 && collectionInfo.columnCount <= 1 -> vertically
        collectionInfo.columnCount > 1 && collectionInfo.rowCount <= 1 -> horizontally
        else -> null to null
    }
    return buildMap {
        forward?.let { put(it, AccessibilityAction.ACTION_SCROLL_FORWARD.id) }
        backward?.let { put(it, AccessibilityAction.ACTION_SCROLL_BACKWARD.id) }
        putAll(directionalScrolls.filterValues { it in offered })
        values.retainAll(offered)
    }
}

private fun AccessibilityAction.toNodeAction(): NodeAction? {
    val isCustom = id ushr PACKAGE_SHIFT > ANDROID_PACKAGE
    val kind = standardActions[id] ?: ActionKind.CUSTOM.takeIf { isCustom } ?: return null
    return NodeAction(id, kind, label?.toString())
}
