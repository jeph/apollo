package io.jeph.apollo.control

/** What the channel's `perform` asks for. */
internal data class ControlOrder(
    val task: String,
    val confirmSensitive: Boolean,
    val action: PhoneAction
)

internal class ActionArguments(private val values: Map<*, *>) {
    fun order() = ControlOrder(text("task"), flag("confirmSensitive"), action())

    private fun action(): PhoneAction = when (val kind = text("kind")) {
        "open_app" -> PhoneAction.OpenApp(text("app"))

        "open_link" -> PhoneAction.OpenLink(text("link"))

        "tap" -> PhoneAction.Tap(tapTarget(), choice("gesture"))

        "type" -> PhoneAction.TypeText(
            text = text("text"),
            element = optional("element")?.let { number("element") },
            replace = flag("replace"),
            submit = flag("submit")
        )

        "scroll" -> PhoneAction.Scroll(
            choice("direction"),
            optional("element")?.let { number("element") }
        )

        "swipe" -> PhoneAction.Swipe(point("x", "y"), point("toX", "toY"), flag("hold"))

        "press_key" -> PhoneAction.PressKey(choice("key"))

        "perform" -> PhoneAction.Perform(
            number("element"),
            text("name"),
            optional("value")?.let { text("value") }
        )

        else -> refuse(PhoneError.FAILED, "Apollo doesn't know the action \"$kind\".")
    }

    private fun tapTarget(): TapTarget = if (optional("element") == null) {
        TapTarget.Point(point("x", "y"))
    } else {
        TapTarget.Element(number("element"))
    }

    private fun point(x: String, y: String) = PicturePoint(number(x), number(y))

    private fun optional(name: String): Any? = values[name]

    private fun text(name: String): String = values[name] as? String ?: invalid(name)

    private fun flag(name: String): Boolean = values[name] as? Boolean ?: invalid(name)

    private fun number(name: String): Int = values[name] as? Int ?: invalid(name)

    private inline fun <reified T : Enum<T>> choice(name: String): T {
        val wanted = text(name)
        return enumValues<T>().find { it.name.lowercase() == wanted } ?: invalid(name)
    }

    private fun invalid(name: String): Nothing =
        refuse(PhoneError.FAILED, "The action's \"$name\" is missing or invalid.")
}
