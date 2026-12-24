package io.jeph.apollo.control

private val RUNNING_VALUE = Regex("""\d+(:\d{2})+([.,]\d+)?|\d+([.,]\d+)?\s?%""")

internal data class PlacedText(val text: String, val position: ItemPosition?)

/**
 * Leaves out times and percentages, which run while a control stays the same. They stay in where
 * nothing else tells two places on the screen apart, as in a list of alarms.
 */
internal class RunningTexts {
    private val alike = HashMap<String, MutableSet<String>>()
    private val settled = HashMap<PlacedText, String>()

    fun add(text: String) {
        alike.getOrPut(stopped(text)) { mutableSetOf() } += text
    }

    /** Only call this once every text is added. */
    fun settled(placed: PlacedText): String = settled.getOrPut(placed) { settle(placed) }

    private fun settle(placed: PlacedText): String {
        val stopped = stopped(placed.text)
        val isAmbiguous = alike[stopped].orEmpty().size > 1
        if (stopped == placed.text || isAmbiguous) return placed.text
        return "$stopped ${placed.position}"
    }

    private fun stopped(text: String) = RUNNING_VALUE.replace(text, "#")
}
