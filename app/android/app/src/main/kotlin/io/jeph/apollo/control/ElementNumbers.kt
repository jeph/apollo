package io.jeph.apollo.control

internal class ElementNumbers {
    private data class Identity(
        val key: Any,
        val role: ElementRole,
        val label: String?,
        val surroundings: List<Surrounding>
    )

    private var known = emptyMap<Identity, Int>()
    private var last = 0

    fun number(
        windows: List<Pair<ScreenWindow, List<ScreenElement>>>,
        surroundings: Surroundings
    ): List<ListedWindow> {
        val current = HashMap<Identity, Int>()
        val listed = windows.map { (window, elements) ->
            ListedWindow(
                window.packageName,
                window.bounds,
                window.layer,
                number(elements, surroundings, current),
                window.kind
            )
        }
        known = current
        return listed
    }

    private fun number(
        elements: List<ScreenElement>,
        surroundings: Surroundings,
        current: MutableMap<Identity, Int>
    ): List<ListedElement> = buildList {
        fun add(element: ScreenElement, depth: Int, rowLabel: String?) {
            val identity = Identity(
                element.key,
                element.role,
                element.label,
                surroundings.of(element)
            )
            val number = current.getOrPut(identity) { known[identity] ?: ++last }
            add(ListedElement(number, element, depth, rowLabel))
            val row = element.label.takeUnless { element.role.isStructure } ?: rowLabel
            element.children.forEach { add(it, depth + 1, row) }
        }
        elements.forEach { add(it, depth = 0, rowLabel = null) }
    }
}
