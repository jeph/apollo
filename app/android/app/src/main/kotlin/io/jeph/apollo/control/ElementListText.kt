package io.jeph.apollo.control

import java.math.BigDecimal
import java.math.RoundingMode

internal const val MAX_ELEMENTS_LENGTH = 24_000

private const val EMPTY_SCREEN = "Nothing on this screen can be read."
private const val KEYBOARD_OPEN = "The keyboard is open."
private const val MORE_ELEMENTS = "The list ends here, but the screen has more elements."

internal class RenderedElements(val text: String, val listed: List<ListedElement>)

private class Line(val text: String, val element: ListedElement? = null)

internal fun renderElements(
    windows: List<ListedWindow>,
    capture: ScreenCapture,
    nameOf: (packageName: String) -> String
): RenderedElements {
    val lines = buildList {
        if (windows.keyboard != null) add(Line(KEYBOARD_OPEN))
        addWindows(windows.filter { it.elements.isNotEmpty() }, nameOf)
        if (windows.all { it.elements.isEmpty() }) add(Line(EMPTY_SCREEN))
    }
    if (capture.isComplete && lines.sumOf { it.text.length + 1 } <= MAX_ELEMENTS_LENGTH + 1) {
        return rendered(lines)
    }
    var room = MAX_ELEMENTS_LENGTH - MORE_ELEMENTS.length
    val fitting = lines.takeWhile { line ->
        room -= line.text.length + 1
        room >= 0
    }
    return rendered(fitting + Line(MORE_ELEMENTS))
}

private fun rendered(lines: List<Line>) =
    RenderedElements(lines.joinToString("\n") { it.text }, lines.mapNotNull { it.element })

private fun MutableList<Line>.addWindows(
    windows: List<ListedWindow>,
    nameOf: (packageName: String) -> String
) {
    val isShared = windows.size > 1
    for (window in windows) {
        if (isShared) add(Line("app " + quoted(window.packageName?.let(nameOf).orEmpty())))
        val indent = if (isShared) 1 else 0
        window.elements.mapTo(this) { Line("  ".repeat(it.depth + indent) + it.described(), it) }
    }
}

private fun ListedElement.described(): String = buildList {
    add("[$number]")
    add(element.role.word)
    element.label?.let { add(quoted(it)) }
    addAll(element.states())
    if (element.actions.isNotEmpty()) add("actions: " + element.actions.keys.joinToString())
}.joinToString(" ")

private fun ScreenElement.states(): List<String> = listOfNotNull(
    value?.let { "value " + quoted(it) },
    node.range?.takeIf { it.max > it.min }?.described(),
    checkedWord(),
    "selected".takeIf { node.isSelected },
    expansionWord(),
    describedState()?.let { "state " + quoted(it) },
    "password".takeIf { isPassword },
    "focused".takeIf { node.isFocused },
    "disabled".takeUnless { node.isEnabled },
    "scrollable".takeIf { node.isScrollable }
)

private fun ScreenElement.describedState(): String? {
    if (checked != null || isPassword) return null
    return cleaned(node.stateDescription)?.takeUnless { label?.mentions(it) == true }
}

private fun ScreenElement.checkedWord(): String? = when (checked) {
    null -> null
    CheckedState.PARTIAL -> "partly checked"
    CheckedState.ON -> if (role == ElementRole.SWITCH) "on" else "checked"
    CheckedState.OFF -> if (role == ElementRole.SWITCH) "off" else "not checked"
}

private fun ScreenElement.expansionWord(): String? {
    val canExpand = node.actions.any { it.kind == ActionKind.EXPAND }
    val canCollapse = node.actions.any { it.kind == ActionKind.COLLAPSE }
    return when {
        canExpand == canCollapse -> null
        canExpand -> "collapsed"
        else -> "expanded"
    }
}

private fun ValueRange.described() =
    "value ${current.short()} range ${min.short()} to ${max.short()}"

private fun Float.short(): String = if (isFinite()) {
    BigDecimal(toDouble()).setScale(2, RoundingMode.HALF_UP).stripTrailingZeros().toPlainString()
} else {
    "unknown"
}
