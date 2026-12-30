package io.jeph.apollo.control

/** [rowLabel] names the labelled control that holds this element, such as its list row. */
internal data class ListedElement(
    val number: Int,
    val element: ScreenElement,
    val depth: Int,
    val rowLabel: String?
)

internal data class ListedWindow(
    val packageName: String?,
    val bounds: ScreenArea,
    val layer: Int,
    val elements: List<ListedElement>,
    val kind: WindowKind
)

internal val List<ListedWindow>.keyboard
    get() = find { it.kind == WindowKind.KEYBOARD && !it.bounds.isEmpty }

internal class Screen(
    val packageName: String?,
    val description: ScreenDescription,
    val listed: Map<Int, ListedElement>,
    val windows: List<ListedWindow>
) {
    /** The window in use. */
    val front: ListedWindow? get() = windows.firstOrNull { it.kind.isOperable }

    val keyboard get() = windows.keyboard

    fun packageAt(x: Int, y: Int): String? =
        elementAt(x, y)?.element?.packageName ?: windowAt(x, y)?.packageName

    fun windowKindAt(x: Int, y: Int): WindowKind? = windowAt(x, y)?.kind

    fun elementAt(x: Int, y: Int): ListedElement? {
        val under = windowAt(x, y)?.elements.orEmpty().filter { it.element.area.contains(x, y) }
        return under.lastOrNull { !it.element.role.isStructure } ?: under.lastOrNull()
    }

    fun windowOf(element: ListedElement): ListedWindow? =
        windows.find { window -> window.elements.any { it === element } }

    /** Without what lies outside of its window or behind the keyboard. */
    fun visibleAreaOf(element: ListedElement): ScreenArea {
        val area = element.element.area
        val window = windowOf(element) ?: return area
        return aboveKeyboard(area.within(window.bounds), window)
    }

    fun aboveKeyboard(area: ScreenArea, window: ListedWindow): ScreenArea {
        val keyboard = keyboard?.takeIf { it.layer > window.layer } ?: return area
        val isAcross = keyboard.bounds.left <= area.left && keyboard.bounds.right >= area.right
        return if (isAcross) area.copy(bottom = minOf(area.bottom, keyboard.bounds.top)) else area
    }

    fun windowAt(x: Int, y: Int): ListedWindow? =
        windows.filter { it.bounds.contains(x, y) }.maxByOrNull { it.layer }
}

internal class ScreenLister(private val appLabel: (packageName: String) -> String?) {
    private val numbers = ElementNumbers()
    private val passwords = PasswordMemory()

    fun list(capture: ScreenCapture): Screen {
        val trimmer = ScreenTrimmer(capture.display)
        val surroundings = Surroundings(capture.display)
        val trimmed = capture.windows.map { window ->
            val root = window.root?.let(passwords::applyTo)
            root?.let(surroundings::read)
            window to root?.let { trimmer.trim(it) }.orEmpty()
        }
        val windows = numbers.number(trimmed, surroundings)
        val rendered = renderElements(windows, capture, ::nameOf)
        val current = capture.windows
            .firstOrNull { it.kind.isOperable }
            ?.packageName
        return Screen(
            packageName = current,
            description = ScreenDescription(current?.let(::nameOf), rendered.text),
            listed = rendered.listed.associateBy { it.number },
            windows = windows
        )
    }

    private fun nameOf(packageName: String): String = cleaned(appLabel(packageName)) ?: packageName
}
