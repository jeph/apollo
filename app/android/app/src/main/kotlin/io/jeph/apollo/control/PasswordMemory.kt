package io.jeph.apollo.control

private const val MAX_REMEMBERED = 100

/** Many apps stop calling a field a password while they show what was typed. */
internal class PasswordMemory {
    private val known = LinkedHashSet<Any>()

    fun applyTo(node: ScreenNode): ScreenNode {
        val isPassword = node.isPassword || node.key in known || node.asksForPassword()
        if (isPassword) remember(node.key)
        return node.copy(isPassword = isPassword, children = node.children.map(::applyTo))
    }

    private fun remember(key: Any) {
        known.remove(key)
        known.add(key)
        if (known.size > MAX_REMEMBERED) known.remove(known.first())
    }
}

private fun ScreenNode.asksForPassword(): Boolean {
    if (specificRole() != ElementRole.TEXT_FIELD) return false
    return listOfNotNull(contentDescription, hint, labelledBy, text.takeIf { isShowingHint })
        .any(PASSWORD_WORDS::matches)
}
