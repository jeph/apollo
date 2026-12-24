package io.jeph.apollo.control

internal const val TASK = "question-1"
internal const val NEXT_TASK = "question-2"

internal val MESSAGES = ControlledApp("com.example.messages", "Messages")
internal val MAIL = ControlledApp("com.example.mail", "Mail")
internal val SYSTEM_UI = ControlledApp("com.android.systemui", "System UI")
internal val SETTINGS = ControlledApp("com.android.settings", "Settings")

internal class RememberedApps : AllowedApps {
    private val apps = mutableMapOf<String, ControlledApp>()

    override fun all() = apps.values.toList()

    override fun add(app: ControlledApp) {
        apps[app.packageName] = app
    }

    override fun remove(packageName: String) {
        apps.remove(packageName)
    }
}

internal fun tap(gesture: TapGesture = TapGesture.TAP) =
    PhoneAction.Tap(TapTarget.Element(7), gesture)

internal fun type(text: String, submit: Boolean, replace: Boolean = false) =
    PhoneAction.TypeText(text, element = 7, replace = replace, submit = submit)

internal fun press(key: PhoneKey) = PhoneAction.PressKey(key)

internal fun perform(name: String) = PhoneAction.Perform(element = 7, name = name, value = null)

internal fun buttonFacts(label: String?, action: String? = null) = element("button", label, action)

internal fun element(role: String?, label: String?, action: String? = null) = ElementFacts(
    label = label,
    hint = null,
    role = role,
    isPassword = false,
    isEditable = false,
    action = action,
    valueAfterTyping = null
)

internal fun field(
    label: String? = null,
    hint: String? = null,
    role: String = "text field",
    isPassword: Boolean = false,
    valueAfterTyping: String? = null
) = ElementFacts(
    label = label,
    hint = hint,
    role = role,
    isPassword = isPassword,
    isEditable = true,
    action = null,
    valueAfterTyping = valueAfterTyping
)

internal fun request(
    action: PhoneAction,
    app: ControlledApp? = MESSAGES,
    element: ElementFacts? = null,
    task: String = TASK,
    onHomeOrSystemBar: Boolean = false,
    screenNamesApollo: Boolean = false,
    confirmSensitive: Boolean = true,
    userPicksApp: Boolean = false,
    isSwipedScroll: Boolean = false
) = ControlRequest(
    task,
    action,
    app,
    element,
    onHomeOrSystemBar,
    screenNamesApollo,
    confirmSensitive,
    userPicksApp,
    isSwipedScroll
)
