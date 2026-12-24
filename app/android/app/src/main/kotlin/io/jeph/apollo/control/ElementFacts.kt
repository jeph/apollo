package io.jeph.apollo.control

private const val MAX_CONTROL_WORDS = 8
private const val MAX_OTHER_WORDS = 4

private val CONTROL_ROLES = setOf("button", "link", "menu item", "tab")

internal data class ElementFacts(
    val label: String?,
    val hint: String?,
    val role: String?,
    val isPassword: Boolean,
    val isEditable: Boolean,
    val action: String?,
    val valueAfterTyping: String?
)

internal fun ElementFacts.wording(): List<String> =
    listOfNotNull(label, hint, action).filter { it.isNotBlank() }

internal fun ElementFacts.isPasswordField(): Boolean =
    isPassword || (isEditable && wording().any(PASSWORD_WORDS::matches))

internal fun ElementFacts.namesApollo(): Boolean = namesApollo(wording())

internal fun namesApollo(texts: Iterable<String>): Boolean =
    texts.any { "apollo" in normalised(it) }

internal fun ElementFacts.sensitiveWording(): String? {
    val isControl = normalised(role.orEmpty()) in CONTROL_ROLES
    val maxWords = if (isControl) MAX_CONTROL_WORDS else MAX_OTHER_WORDS
    return listOfNotNull(label, hint).find { isSensitive(it, maxWords) }
        ?: action?.takeIf(::isSensitiveActionName)
}

internal fun isSensitiveActionName(name: String): Boolean = isSensitive(name, MAX_CONTROL_WORDS)

private fun isSensitive(text: String, maxWords: Int): Boolean =
    wordCount(text) <= maxWords && SENSITIVE_WORDS.matches(text)

internal fun ElementFacts?.isSensitiveToTouch(): Boolean =
    this != null && !isEditable && isSensitive()

internal fun ElementFacts?.isSensitive(): Boolean = when {
    this == null -> false
    isEditable -> takesMessages()
    else -> sensitiveWording() != null
}

internal fun ElementFacts?.takesMessages(): Boolean {
    if (this == null || (wording() + role.orEmpty()).any(SEARCH_WORDS::matches)) return false
    return wording().any { MESSAGE_WORDS.matches(it) || SENSITIVE_WORDS.matches(it) }
}
