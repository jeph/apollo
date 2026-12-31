package io.jeph.apollo.pilot

/** Shows on the screen what Skydive draws and writes. */
internal class InkBoard(private val canvas: PilotCanvas, private val reports: PilotReports) {
    private val ink = Ink()

    fun draw(command: InkCommand): Miss? {
        if (!ink.draw(command)) return Miss.UNSUPPORTED
        canvas.show(ink.marks)
        val text = command.text?.trim().orEmpty()
        if (command.tool.startsWith("text") && text.isNotEmpty()) reports.wrote(text)
        return null
    }

    /** Returns whether there was anything to take away. */
    fun wipe(): Boolean {
        val hadInk = ink.marks.isNotEmpty()
        ink.clear()
        canvas.show(ink.marks)
        return hadInk
    }
}
