package io.jeph.apollo.control

private val MOVING_ROLES = setOf(ElementRole.SLIDER, ElementRole.PROGRESS_BAR)

internal data class Surrounding(val text: String, val index: Int)

/**
 * What stands around each control. Apps reuse the views of a row for another entry, and then a
 * control such as "Delete" looks the same although it now belongs to something else.
 */
internal class Surroundings(private val display: ScreenArea) {
    private class Group(
        val node: ScreenNode,
        val role: ElementRole?,
        val texts: List<String>,
        val inside: List<Group>,
        display: ScreenArea
    ) {
        val isControl = node.isControl(role)
        val hasControl: Boolean = isControl || inside.any { it.hasControl }
        val scrolls = node.isScrollable || role == ElementRole.LIST
        val isSmall = node.bounds.within(display).size in 1..display.size / 2
        val holdsContent = !node.changesByItself(role) && inside.any { it.hasContent }
        private val isContent =
            node.label(role) != null && !isControl && role?.isStructure != true
        val hasContent: Boolean = !isControl && (isContent || holdsContent)

        val keys: List<Any> = inside.flatMap { it.keys } + node.key
        val openInside = inside.flatMap { it.openControls }
        val openControls: List<Any> =
            openInside.takeUnless { (isSmall || scrolls) && inside.any { it.hasContent } }
                .orEmpty() + listOfNotNull(node.key.takeIf { isControl })

        private val isItem = node.isCollectionItem || role == ElementRole.ITEM
        private val isWhole = inside.any { it.hasContent } &&
            (texts.size > 1 || inside.any { it.hasControl })
        val isKnownRow = isItem && isWhole
        val isLikelyRow = isKnownRow || (isWhole && hasContent)
        val isLoose = !isItem && !isLikelyRow
    }

    private val around = HashMap<Any, MutableList<Pair<PlacedText, Int>>>()
    private val runningTexts = RunningTexts()

    fun read(root: ScreenNode) {
        visit(root)
    }

    fun of(element: ScreenElement): List<Surrounding> {
        val isOnlyScrolled = element.role.isStructure && element.actions.isEmpty()
        if (isOnlyScrolled) return emptyList()
        return around[element.key].orEmpty()
            .map { (placed, index) -> Surrounding(runningTexts.settled(placed), index) }
    }

    private fun visit(node: ScreenNode): Group {
        val role = node.specificRole()
        val inside = node.children.filter { it.isVisible }.map(::visit)
        val label = node.label(role).takeUnless { role in MOVING_ROLES }
        val insideTexts = inside.flatMap { it.texts }
        val texts = listOfNotNull(label) +
            insideTexts.takeUnless { node.changesByItself(role) }.orEmpty()
        val group = Group(node, role, texts, inside, display)
        when {
            role == ElementRole.LIST -> settleRows(inside, insideTexts)

            group.scrolls -> settle(group.openInside, insideTexts)

            group.isSmall && group.holdsContent -> settle(group.openInside, texts)

            !group.isSmall ->
                inside.filter { it.isSmall }.forEach { settle(it.openControls, it.texts) }
        }
        return group
    }

    /** Some apps list the parts of all rows next to each other. Only the whole list tells them. */
    private fun settleRows(children: List<Group>, texts: List<String>) {
        val isFlat = children.any { it.isLoose }
        val (rows, parts) =
            children.partition { it.isKnownRow || (it.isLikelyRow && !isFlat) }
        rows.forEach { settle(it.keys, it.texts, it.node.itemPosition) }
        settle(parts.flatMap { it.keys }, texts)
    }

    private fun settle(keys: List<Any>, texts: List<String>, position: ItemPosition? = null) {
        if (keys.isEmpty()) return
        val text = texts.joinToString()
        val placed = PlacedText(text, position)
        runningTexts.add(text)
        keys.forEachIndexed { index, key ->
            around.getOrPut(key) { mutableListOf() } += placed to index
        }
    }
}

private fun ScreenNode.changesByItself(role: ElementRole?): Boolean =
    isScrollable || isPassword || role == ElementRole.TEXT_FIELD

private fun ScreenNode.isControl(role: ElementRole?): Boolean {
    val isContent = role == null || role.isPassive || role.isStructure || role == ElementRole.ITEM
    return isClickable || namedActions().isNotEmpty() || !isContent
}
