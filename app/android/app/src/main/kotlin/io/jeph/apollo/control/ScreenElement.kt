package io.jeph.apollo.control

internal data class ScreenElement(
    val node: ScreenNode,
    val role: ElementRole,
    val label: String?,
    val checked: CheckedState?,
    val actions: Map<String, Int>,
    val area: ScreenArea,
    val children: List<ScreenElement>
) {
    val key get() = node.key
    val packageName get() = node.packageName
    val isPassword get() = node.isPassword
    val isEditable get() = node.isEditable
    val hint get() = cleaned(node.hint)
    val value get() = if (role == ElementRole.TEXT_FIELD) node.typedText() else null
}

internal fun ScreenNode.label(role: ElementRole?): String? {
    if (role == ElementRole.TEXT_FIELD) return fieldLabel()
    return cleaned(contentDescription)
        ?: cleaned(text.takeUnless { isPassword })
        ?: cleaned(labelledBy)
        ?: cleaned(paneTitle.takeIf { role == ElementRole.DIALOG })
}

internal fun ScreenNode.namedActions(): Map<String, Int> {
    val named = LinkedHashMap<String, Int>()
    for (action in actions) {
        val name = cleanedActionName(action.label) ?: action.kind.defaultName ?: continue
        named[name.distinctFrom(named.keys)] = action.id
    }
    return named
}

private fun ScreenNode.typedText(): String? =
    if (isPassword || isShowingHint) null else cleaned(text)

private fun ScreenNode.fieldLabel(): String? {
    val typed = if (isShowingHint) null else cleaned(text)
    val shownHint = text.takeIf { isShowingHint && !isPassword }
    return listOf(contentDescription, hint, labelledBy, shownHint)
        .firstNotNullOfOrNull { candidate -> cleaned(candidate)?.takeIf { it != typed } }
}

private fun String.distinctFrom(taken: Set<String>): String {
    if (this !in taken) return this
    return generateSequence(2) { it + 1 }.map { "$this ($it)" }.first { it !in taken }
}
