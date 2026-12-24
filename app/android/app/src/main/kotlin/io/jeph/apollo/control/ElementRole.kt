package io.jeph.apollo.control

internal enum class ElementRole(val word: String) {
    BUTTON("button"),
    MENU_ITEM("menu item"),
    TEXT_FIELD("text field"),
    SWITCH("switch"),
    CHECKBOX("checkbox"),
    RADIO_BUTTON("radio button"),
    SLIDER("slider"),
    PROGRESS_BAR("progress bar"),
    TAB("tab"),
    LINK("link"),
    IMAGE("image"),
    LIST("list"),
    ITEM("item"),
    TEXT("text"),
    HEADING("heading"),
    WEB_PAGE("web page"),
    DIALOG("dialog"),
    AREA("area");

    val isStructure get() = this == LIST || this == AREA || this == WEB_PAGE || this == DIALOG
    val isPassive get() = this == TEXT || this == IMAGE || this == HEADING
    val isToggle get() = this == SWITCH || this == CHECKBOX || this == RADIO_BUTTON
}

private val namedRoles = mapOf(
    "button" to ElementRole.BUTTON,
    "popupbutton" to ElementRole.BUTTON,
    "comboboxselect" to ElementRole.BUTTON,
    "menuitem" to ElementRole.MENU_ITEM,
    "switch" to ElementRole.SWITCH,
    "toggle" to ElementRole.SWITCH,
    "togglebutton" to ElementRole.SWITCH,
    "checkbox" to ElementRole.CHECKBOX,
    "radiobutton" to ElementRole.RADIO_BUTTON,
    "slider" to ElementRole.SLIDER,
    "progressindicator" to ElementRole.PROGRESS_BAR,
    "tab" to ElementRole.TAB,
    "link" to ElementRole.LINK,
    "image" to ElementRole.IMAGE,
    "list" to ElementRole.LIST,
    "listitem" to ElementRole.ITEM,
    "heading" to ElementRole.HEADING,
    "rootwebarea" to ElementRole.WEB_PAGE,
    "dialog" to ElementRole.DIALOG,
    "alertdialog" to ElementRole.DIALOG
)

private val classRoles = listOf(
    Regex("Switch$|^Switch(Compat|Material)$|ToggleButton$") to ElementRole.SWITCH,
    Regex("CheckBox$|CheckedTextView$|CompoundButton$") to ElementRole.CHECKBOX,
    Regex("RadioButton$") to ElementRole.RADIO_BUTTON,
    Regex("SeekBar$|RatingBar$|Slider$") to ElementRole.SLIDER,
    Regex("ProgressBar$|ProgressIndicator$") to ElementRole.PROGRESS_BAR,
    Regex("^Tab$|TabView$") to ElementRole.TAB,
    Regex("Button$|^Spinner$") to ElementRole.BUTTON,
    Regex("EditText$|AutoCompleteTextView$") to ElementRole.TEXT_FIELD,
    Regex("ImageView$|^Image$") to ElementRole.IMAGE,
    Regex("RecyclerView$|ListView$|GridView$") to ElementRole.LIST,
    Regex("WebView$") to ElementRole.WEB_PAGE,
    Regex("Dialog$") to ElementRole.DIALOG
)

internal fun ScreenNode.specificRole(): ElementRole? {
    if (isEditable) return ElementRole.TEXT_FIELD
    val role = namedRole() ?: classRole() ?: behaviouralRole()
    val isPressable = isClickable && (role == ElementRole.IMAGE || role == ElementRole.HEADING)
    return role.takeUnless { isPressable }
}

internal fun ScreenNode.genericRole(
    label: String?,
    hasActions: Boolean,
    parent: ElementRole?
): ElementRole? = when {
    isScrollable && (label == null || children.isNotEmpty()) -> ElementRole.AREA
    isCollectionItem || (isClickable && parent == ElementRole.LIST) -> ElementRole.ITEM
    isClickable -> ElementRole.BUTTON
    label != null -> ElementRole.TEXT
    hasActions -> ElementRole.ITEM
    else -> null
}

private fun ScreenNode.namedRole(): ElementRole? =
    roleNames.firstNotNullOfOrNull { name -> namedRoles[name.filter(Char::isLetter).lowercase()] }

private fun ScreenNode.classRole(): ElementRole? {
    val name = className?.substringAfterLast('.')?.substringAfterLast('$') ?: return null
    return classRoles.firstOrNull { (pattern, _) -> pattern.containsMatchIn(name) }?.second
}

private fun ScreenNode.behaviouralRole(): ElementRole? = when {
    actions.any { it.kind == ActionKind.SET_VALUE } -> ElementRole.SLIDER
    range != null -> ElementRole.PROGRESS_BAR
    checked != null && roleNames.isNotEmpty() -> ElementRole.SWITCH
    checked != null -> ElementRole.CHECKBOX
    isHeading -> ElementRole.HEADING
    isCollection -> ElementRole.LIST
    else -> null
}
