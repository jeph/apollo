package io.jeph.apollo.control

import android.graphics.Rect
import android.os.Build
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo

private const val MAX_NODES = 4_000
private const val MAX_DEPTH = 100
private const val MAX_READING_MILLIS = 2_000L
private val PANEL_PARTS = listOf(
    "$SYSTEM_UI_PACKAGE:id/notification_stack_scroller",
    "$SYSTEM_UI_PACKAGE:id/quick_settings_container"
)

internal fun handleOf(element: ScreenElement): AccessibilityNodeInfo? =
    element.key as? AccessibilityNodeInfo

internal fun captureScreen(
    windows: List<AccessibilityWindowInfo>,
    display: ScreenArea,
    ownPackages: Set<String>,
    isUnderSheet: Boolean
): ScreenCapture {
    val walk = NodeWalk(display, isUnderSheet, SystemClock.uptimeMillis() + MAX_READING_MILLIS)
    val read = windows
        .filter { it.isReadable() }
        .sortedByDescending { it.importance() }
        .mapNotNull { window -> walk.readWindow(window, ownPackages) }
    val isKeyboardOpen = read.any { it.kind == WindowKind.KEYBOARD && !it.bounds.isEmpty }
    val capture = ScreenCapture(display, read, isKeyboardOpen, walk.isComplete)
    return if (isUnderSheet) capture.underSheet() else capture
}

private fun AccessibilityWindowInfo.isReadable(): Boolean = when (type) {
    AccessibilityWindowInfo.TYPE_APPLICATION,
    AccessibilityWindowInfo.TYPE_INPUT_METHOD,
    AccessibilityWindowInfo.TYPE_ACCESSIBILITY_OVERLAY,
    AccessibilityWindowInfo.TYPE_SYSTEM
    -> true

    else -> false
}

private fun AccessibilityWindowInfo.importance(): Int = when {
    isActive -> 2
    type == AccessibilityWindowInfo.TYPE_APPLICATION -> 1
    else -> 0
}

private fun AccessibilityWindowInfo.area(): ScreenArea =
    Rect().also(::getBoundsInScreen).toScreenArea()

internal fun Rect.toScreenArea() = ScreenArea(left, top, right, bottom)

private class NodeWalk(
    private val display: ScreenArea,
    private val isUnderSheet: Boolean,
    private val deadline: Long
) {
    private val seen = HashSet<AccessibilityNodeInfo>()
    private val bounds = Rect()

    var isComplete = true
        private set

    fun readWindow(window: AccessibilityWindowInfo, ownPackages: Set<String>): ScreenWindow? {
        val area = window.area()
        if (window.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD) {
            return ScreenWindow(null, area, window.layer, root = null, WindowKind.KEYBOARD)
        }
        val root = if (hasBudget()) window.prefetchedRoot() else null
        val packageName = root?.packageName?.toString()
        return when {
            // Apollo's own overlay moves away from wherever Apollo touches the screen.
            window.type == AccessibilityWindowInfo.TYPE_ACCESSIBILITY_OVERLAY -> null

            packageName in ownPackages ->
                ScreenWindow(packageName, area, window.layer, root = null, WindowKind.APOLLO)

            window.type == AccessibilityWindowInfo.TYPE_SYSTEM && isSystemBar(area, display) ->
                null

            else -> {
                if (root == null && window.isActive) isComplete = false
                val kind = if (window.isPanel(root)) WindowKind.PANEL else WindowKind.APP
                ScreenWindow(packageName, area, window.layer, root?.let { read(it, 0, area) }, kind)
            }
        }
    }

    private fun read(
        info: AccessibilityNodeInfo,
        depth: Int,
        clip: ScreenArea,
        isParentShown: Boolean = true
    ): ScreenNode? {
        info.getBoundsInScreen(bounds)
        val area = bounds.toScreenArea()
        val isShown = info.isShown(area, clip)
        val mayHost = isParentShown && mayHostView(info.className?.toString(), info.childCount)
        if (!seen.add(info) || (!isShown && !mayHost)) return null
        val inside = if (info.isScrollable) area.within(clip) else clip
        val children = readChildren(info, depth + 1, inside, isShown)
        val isNowhere = children.isEmpty() && (!isShown || (isUnderSheet && area.isEmpty))
        return if (isNowhere) null else info.toScreenNode(area, isShown, children)
    }

    // Android calls everything that the sheet covers invisible.
    private fun AccessibilityNodeInfo.isShown(area: ScreenArea, clip: ScreenArea): Boolean =
        if (isUnderSheet) area.isEmpty || !area.within(clip).isEmpty else isVisibleToUser

    private fun readChildren(
        info: AccessibilityNodeInfo,
        depth: Int,
        clip: ScreenArea,
        isShown: Boolean
    ): List<ScreenNode> {
        val isTooDeep = depth > MAX_DEPTH && info.childCount > 0
        if (isTooDeep) isComplete = false
        val count = if (isTooDeep) 0 else info.childCount
        return (0 until count).asSequence()
            .takeWhile { hasBudget() }
            .mapNotNull { info.prefetchedChild(it) }
            .mapNotNull { read(it, depth, clip, isShown) }
            .toList()
    }

    private fun hasBudget(): Boolean {
        val hasBudget = seen.size < MAX_NODES && SystemClock.uptimeMillis() < deadline
        if (!hasBudget) isComplete = false
        return hasBudget
    }
}

// Dialogs that ask for a fingerprint or for screen recording are windows of the same app.
private fun AccessibilityWindowInfo.isPanel(root: AccessibilityNodeInfo?): Boolean =
    type == AccessibilityWindowInfo.TYPE_SYSTEM && root?.packageName == SYSTEM_UI_PACKAGE &&
        PANEL_PARTS.any { root.findAccessibilityNodeInfosByViewId(it).isNotEmpty() }

private fun AccessibilityWindowInfo.prefetchedRoot(): AccessibilityNodeInfo? =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        getRoot(AccessibilityNodeInfo.FLAG_PREFETCH_DESCENDANTS_DEPTH_FIRST)
    } else {
        root
    }

private fun AccessibilityNodeInfo.prefetchedChild(index: Int): AccessibilityNodeInfo? =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        getChild(index, AccessibilityNodeInfo.FLAG_PREFETCH_DESCENDANTS_DEPTH_FIRST)
    } else {
        getChild(index)
    }
