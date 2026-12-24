package io.jeph.apollo.control

internal class ScreenTrimmer(private val display: ScreenArea) {
    fun trim(node: ScreenNode): List<ScreenElement> = trim(node, null)

    private fun trim(node: ScreenNode, parent: ElementRole?): List<ScreenElement> =
        if (node.isVisible) trimVisible(node, parent) else emptyList()

    private fun trimVisible(node: ScreenNode, parent: ElementRole?): List<ScreenElement> {
        val specific = node.specificRole()
        val label = node.label(specific)
        val actions = node.namedActions()
        val role = specific ?: node.genericRole(label, actions.isNotEmpty(), parent)
        val inside = if (node.isPassword) emptyList() else node.children
        val children = inside.flatMap { trim(it, role ?: parent) }
        val area = node.bounds.within(display)
        if (role == null || area.isEmpty) return children
        return shaped(
            ScreenElement(node, role, label, node.checked, actions, area, children),
            isGeneric = specific == null
        )
    }

    private fun shaped(element: ScreenElement, isGeneric: Boolean): List<ScreenElement> = when {
        element.role.isStructure -> structure(element)
        element.role.isPassive -> passive(element)
        element.role == ElementRole.TEXT_FIELD -> listOf(field(element))
        isGeneric && isLayout(element) -> element.children
        isGeneric -> genericControl(element)
        else -> listOf(element.absorbingText())
    }

    private fun isLayout(element: ScreenElement): Boolean {
        val isBare = element.label == null && element.actions.isEmpty()
        val isLargerThanAControl = element.area.size * 2 > display.size
        val holdsMoreThanAControl =
            element.children.any { it.role.isStructure || it.role == ElementRole.TEXT_FIELD }
        return isBare && element.children.isNotEmpty() &&
            (isLargerThanAControl || holdsMoreThanAControl)
    }
}

private val ScreenElement.isPlain get() = role.isPassive && actions.isEmpty()

/** Compose names a field only through the texts inside it. */
private fun field(element: ScreenElement): ScreenElement {
    val (plain, others) = element.children.partition { it.isPlain }
    val name = plain.mapNotNull { it.label }.filterNot { it == element.value }.joinToString()
    return element.copy(label = element.label ?: cleaned(name), children = others)
}

private fun structure(element: ScreenElement): List<ScreenElement> {
    val children = element.children.filterNot { it.isPlain && it.label == element.label }
    val isNeeded = when (element.role) {
        ElementRole.DIALOG -> children.isNotEmpty()

        ElementRole.WEB_PAGE -> children.singleOrNull()?.role != ElementRole.WEB_PAGE

        ElementRole.LIST ->
            element.node.isScrollable || element.label != null || element.actions.isNotEmpty() ||
                children.size > 1

        else -> true
    }
    return if (isNeeded) listOf(element.copy(children = children)) else children
}

private fun passive(element: ScreenElement): List<ScreenElement> {
    val label = if (element.role == ElementRole.HEADING) element.joinedLabel() else element.label
    val rest = element.children
        .filterNot { it.isPlain && label?.mentions(it.label.orEmpty()) == true }
    val isRepeated = element.actions.isEmpty() && rest.any { it.label == label }
    if (label == null || isRepeated) return rest
    return listOf(element.copy(label = label, children = emptyList())) + rest
}

private fun genericControl(element: ScreenElement): List<ScreenElement> {
    val control = element.absorbingText()
    val only = control.children.singleOrNull()
    return when {
        element.node.isClickable -> listOf(
            control.adoptingToggle(fallback = element.pressableRole())
        )

        control.label != null || control.actions.isNotEmpty() -> listOf(control)

        only != null && only.isGenericButton -> listOf(only.copy(role = control.role))

        else -> control.children
    }
}

private val ScreenElement.isGenericButton
    get() = role == ElementRole.BUTTON && node.specificRole() == null

private fun ScreenElement.pressableRole(): ElementRole {
    val texts = children.count { it.isPlain && it.role != ElementRole.IMAGE }
    val hasControls = children.any { !it.isPlain }
    return if (texts > 1 || (texts == 1 && hasControls)) ElementRole.ITEM else role
}

private fun ScreenElement.adoptingToggle(fallback: ElementRole): ScreenElement {
    val toggle = children.singleOrNull { it.role.isToggle && !it.node.isClickable }
        ?: return copy(role = fallback)
    return copy(
        role = toggle.role,
        label = label ?: toggle.label,
        checked = toggle.checked,
        children = children.filterNot { it === toggle }
    )
}

private fun ScreenElement.absorbingText() =
    copy(label = joinedLabel(), children = children.filterNot { it.isPlain })

private fun ScreenElement.joinedLabel(): String? {
    val plain = children.filter { it.isPlain }
    val written = plain.filter { it.role != ElementRole.IMAGE }.map { it.label }
    val added = plain
        .filterNot { it.role == ElementRole.IMAGE && it.label in written }
        .mapNotNull { it.label }
        .filterNot { label?.mentions(it) == true }
    return cleaned((listOfNotNull(label) + added).joinToString())
}
