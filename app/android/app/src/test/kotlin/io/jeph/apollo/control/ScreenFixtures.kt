package io.jeph.apollo.control

internal val fullScreen = ScreenArea(0, 0, 1080, 2400)

internal fun newLister() = ScreenLister { packageName ->
    mapOf(
        "com.mail" to "Mail",
        "com.maps" to "Maps",
        "com.android.settings" to "Settings",
        "com.android.systemui" to "System UI"
    )[packageName]
}

internal fun row(index: Int) = ScreenArea(0, index * 100, 1080, index * 100 + 100)

internal fun window(
    vararg nodes: ScreenNode,
    packageName: String = "com.mail",
    bounds: ScreenArea = fullScreen,
    layer: Int = 1
) = ScreenWindow(
    packageName,
    bounds,
    layer,
    ScreenNode(
        key = "$packageName root",
        bounds = bounds,
        packageName = packageName,
        className = "android.widget.FrameLayout",
        children = nodes.toList()
    )
)

internal fun screenOf(vararg nodes: ScreenNode) = ScreenCapture(fullScreen, listOf(window(*nodes)))

internal fun textOf(vararg nodes: ScreenNode): String =
    newLister().list(screenOf(*nodes)).description.elements

internal fun text(
    text: String,
    key: Any = "text $text",
    bounds: ScreenArea = row(1),
    className: String = "android.widget.TextView"
) = ScreenNode(key = key, bounds = bounds, className = className, text = text)

internal fun button(label: String, key: Any = "button $label", bounds: ScreenArea = row(1)) =
    ScreenNode(
        key = key,
        bounds = bounds,
        packageName = "com.mail",
        className = "android.widget.Button",
        text = label,
        isClickable = true
    )

internal fun container(
    vararg children: ScreenNode,
    key: Any = "container",
    bounds: ScreenArea = row(1)
) = ScreenNode(
    key = key,
    bounds = bounds,
    packageName = "com.mail",
    className = "android.widget.LinearLayout",
    children = children.toList()
)

internal fun list(vararg children: ScreenNode, isScrollable: Boolean = true) = ScreenNode(
    key = "list",
    bounds = fullScreen,
    className = "androidx.recyclerview.widget.RecyclerView",
    isCollection = true,
    isScrollable = isScrollable,
    children = children.toList()
)
