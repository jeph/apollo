package io.jeph.apollo.pilot.desktop

import io.jeph.apollo.pilot.COMMANDS
import io.jeph.apollo.pilot.PICTURE_TIME
import io.jeph.apollo.pilot.TOOL_CALL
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
 * done as long as Apollo's own sheet is there. So Skydive's first orders wait for both, and
 * whatever comes after them. Then they go to [pass].
 */
internal class FirstOrders(private val scope: CoroutineScope, private val pass: (String) -> Unit) {
    private val messages = ArrayDeque<String>()
    private var waiting: Job? = null
    private var isClockKnown = false
    private var isScreenFree = false

    fun receive(message: String) {
        messages += message
        passWhatCanBegin()
        if (messages.isEmpty() || waiting != null) return
        waiting = scope.launch {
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
        while (messages.isNotEmpty() && !isTooEarly(messages.first())) {
            pass(messages.removeFirst())
        }
        if (messages.isNotEmpty()) return
        waiting?.cancel()
        waiting = null
    }

    private fun isTooEarly(message: String) =
        (!isClockKnown && datesPicture(message)) || (!isScreenFree && isOrder(message))
}

/** Whether it says which picture Skydive decided on, by WebRTC's clock. */
private fun datesPicture(message: String) = PICTURE_TIME in message

/** Whether Skydive wants something done. */
private fun isOrder(message: String) = COMMANDS in message || TOOL_CALL in message
