package io.jeph.apollo.control

internal data class ScreenPoint(val x: Int, val y: Int)

internal data class ScreenArea(val left: Int, val top: Int, val right: Int, val bottom: Int) {
    val width get() = (right - left).coerceAtLeast(0)
    val height get() = (bottom - top).coerceAtLeast(0)
    val size get() = width.toLong() * height
    val isEmpty get() = size == 0L

    val middle get() = ScreenPoint((left + right) / 2, (top + bottom) / 2)

    fun contains(x: Int, y: Int) = x in left until right && y in top until bottom

    fun within(other: ScreenArea) = ScreenArea(
        maxOf(left, other.left),
        maxOf(top, other.top),
        minOf(right, other.right),
        minOf(bottom, other.bottom)
    )
}

internal enum class CheckedState { OFF, PARTIAL, ON }

internal data class ValueRange(val current: Float, val min: Float, val max: Float)

internal enum class ActionKind(val defaultName: String?) {
    CUSTOM(null),
    LONG_CLICK(null),
    EXPAND("Expand"),
    COLLAPSE("Collapse"),
    DISMISS("Dismiss"),
    COPY("Copy"),
    CUT("Cut"),
    PASTE("Paste"),
    SET_VALUE("Set value")
}

internal data class NodeAction(val id: Int, val kind: ActionKind, val label: String? = null)

internal data class ItemPosition(val row: Int, val column: Int)

internal data class ScreenNode(
    val key: Any,
    val bounds: ScreenArea,
    val packageName: String? = null,
    val className: String? = null,
    val roleNames: List<String> = emptyList(),
    val text: String? = null,
    val contentDescription: String? = null,
    val hint: String? = null,
    val labelledBy: String? = null,
    val paneTitle: String? = null,
    val stateDescription: String? = null,
    val checked: CheckedState? = null,
    val range: ValueRange? = null,
    val isVisible: Boolean = true,
    val isClickable: Boolean = false,
    val isScrollable: Boolean = false,
    val isEditable: Boolean = false,
    val isPassword: Boolean = false,
    val isShowingHint: Boolean = false,
    val isEnabled: Boolean = true,
    val isSelected: Boolean = false,
    val isFocused: Boolean = false,
    val selectionStart: Int = -1,
    val selectionEnd: Int = -1,
    val isHeading: Boolean = false,
    val isCollection: Boolean = false,
    val isCollectionItem: Boolean = false,
    val itemPosition: ItemPosition? = null,
    val actions: List<NodeAction> = emptyList(),
    val scrolls: Map<ScrollDirection, Int> = emptyMap(),
    val children: List<ScreenNode> = emptyList()
) {
    val visibleChildren: List<ScreenNode>
        get() = children.mapNotNull { child ->
            if (child.isVisible) child else child.hosted?.takeIf { it.isVisible }
        }

    private val hosted
        get() = children.singleOrNull().takeIf { mayHostView(className, children.size) }
}

/**
 * Compose calls the host of an Android view invisible, but not the view inside it. An invisible
 * web view is no such host. Its page still calls itself visible.
 */
internal fun mayHostView(className: String?, childCount: Int): Boolean =
    childCount == 1 && className != WEB_VIEW

private const val WEB_VIEW = "android.webkit.WebView"

/** A panel is the notification shade or the quick settings. */
internal enum class WindowKind(val isOperable: Boolean) {
    APP(isOperable = true),
    PANEL(isOperable = true),
    KEYBOARD(isOperable = false),
    APOLLO(isOperable = false)
}

/** Only operable windows have a [root]. */
internal data class ScreenWindow(
    val packageName: String?,
    val bounds: ScreenArea,
    val layer: Int,
    val root: ScreenNode?,
    val kind: WindowKind = WindowKind.APP
)

/** The first operable window in [windows] is the one in use. */
internal data class ScreenCapture(
    val display: ScreenArea,
    val windows: List<ScreenWindow>,
    val isComplete: Boolean = true
) {
    /** Without the assistant's sheet and its keyboard, which no picture shows and which close. */
    fun underSheet() = copy(
        windows = windows.filterNot {
            it.kind == WindowKind.APOLLO || it.kind == WindowKind.KEYBOARD
        }
    )
}

internal fun isSystemBar(window: ScreenArea, display: ScreenArea): Boolean =
    minOf(window.width, window.height) * BARS_PER_DISPLAY <= maxOf(display.width, display.height)

private const val BARS_PER_DISPLAY = 12
