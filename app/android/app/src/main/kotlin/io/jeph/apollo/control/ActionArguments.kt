package io.jeph.apollo.control

private const val PERCENT = 100f

/** What the channel's `perform` asks for. */
internal data class ControlOrder(val task: String, val action: AndroidAction)

internal class ActionArguments(private val values: Map<*, *>) {
    fun order() = ControlOrder(text("task"), action())

    private fun action(): AndroidAction = when (val kind = text("kind")) {
        "open_app" -> AndroidAction.OpenApp(text("app"))

        "open_link" -> AndroidAction.OpenLink(text("link"))

        "tap" -> AndroidAction.Tap(tapTarget(), choice("gesture"))

        "type" -> AndroidAction.TypeText(
            text = text("text"),
            element = optional("element")?.let { number("element") },
            replace = flag("replace"),
            submit = flag("submit")
        )

        "scroll" -> AndroidAction.Scroll(
            choice("direction"),
            optional("element")?.let { number("element") }
        )

        "swipe" -> AndroidAction.Swipe(point("x", "y"), point("toX", "toY"), flag("hold"))

        "pinch" -> pinch()

        "press_key" -> AndroidAction.PressKey(choice("key"))

        "perform" -> AndroidAction.Perform(
            number("element"),
            text("name"),
            optional("value")?.let { text("value") }
        )

        else -> refuse(AndroidControlError.FAILED, "Apollo doesn't know the action \"$kind\".")
    }

    private fun pinch(): AndroidAction {
        val hasTarget = optional("element") != null || optional("x") != null
        val percent = number("scalePercent")
        return AndroidAction.Pinch(
            target = if (hasTarget) tapTarget() else null,
            scale = if (percent > 0) percent / PERCENT else invalid("scalePercent"),
            rotation = number("rotation")
        )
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
        refuse(AndroidControlError.FAILED, "The action's \"$name\" is missing or invalid.")
}
