package io.jeph.apollo.pilot

/** Shows on the screen what Skydive draws and writes. */
class InkBoard(
    private val show: (List<InkMark>) -> Unit,
    private val wrote: (text: String) -> Unit
) {
    private val ink = Ink()

    fun draw(command: InkCommand): Miss? {
        if (!ink.draw(command)) return Miss.UNSUPPORTED
        show(ink.marks)
        val text = command.text?.trim().orEmpty()
        if (command.tool.startsWith("text") && text.isNotEmpty()) wrote(text)
        return null
    }

    /** Returns whether there was anything to take away. */
    fun wipe(): Boolean {
        val hadInk = ink.marks.isNotEmpty()
        ink.clear()
        show(ink.marks)
        return hadInk
    }
}
