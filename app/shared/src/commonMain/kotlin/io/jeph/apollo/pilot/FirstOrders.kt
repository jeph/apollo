package io.jeph.apollo.pilot

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * WebRTC tells its clock about once a second, and not before the first pictures have gone out. The
 * sheet closes once Skydive is there.
 */
private const val LONGEST_WAIT_MS = 2_500L

/**
 * Without the clock, nobody can tell whether Skydive decided on an old picture. And nothing can be
 * done as long as Apollo's own sheet is there. The orders wait together, but the rest goes
 * straight to [pass]. In particular, Dart needs session.created to close the sheet.
 */
class FirstOrders(private val scope: CoroutineScope, private val pass: (String) -> Unit) {
    private val messages = ArrayDeque<String>()
    private var waiting: Job? = null
    private var isClockKnown = false
    private var isScreenFree = false
    private var needsClock = false

    fun receive(message: String) {
        if (isScreenFree && isClockKnown) return pass(message)
        val dated = !isClockKnown && PICTURE_TIME in message
        val canBegin = isScreenFree && messages.isEmpty() && !dated
        if (canBegin || !isOrder(message)) return pass(message)
        if (dated) needsClock = true
        messages += message
        waiting = waiting ?: scope.launch {
            delay(LONGEST_WAIT_MS)
            isClockKnown = true
            isScreenFree = true
            passWhatCanBegin()
        }
    }

    fun clockShowed() {
        isClockKnown = true
        passWhatCanBegin()
    }

    fun sheetLeft() {
        isScreenFree = true
        passWhatCanBegin()
    }

    /** Returns what still waits, which then never goes to [pass]. */
    fun takeBack(): List<String> {
        val waited = messages.toList()
        messages.clear()
        passWhatCanBegin()
        return waited
    }

    private fun passWhatCanBegin() {
        val ready = isScreenFree && (!needsClock || isClockKnown)
        if (!ready && messages.isNotEmpty()) return
        waiting?.cancel()
        waiting = null
        needsClock = false
        while (messages.isNotEmpty()) pass(messages.removeFirst())
    }
}

/** Only what Pilot does on the screen. In particular, session.created can mention the tools. */
private fun isOrder(message: String): Boolean {
    val event = eventObject(message) ?: return false
    return when (event.text("type")) {
        COMMANDS -> true
        TOOL_CALL -> event.text("name") in PilotTools.NAMES
        else -> false
    }
}
