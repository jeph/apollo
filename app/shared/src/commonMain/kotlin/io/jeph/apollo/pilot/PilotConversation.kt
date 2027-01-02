package io.jeph.apollo.pilot

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/** What Skydive hears after the user or the display changed something. */
class PilotNotes(val takenOver: String, val wiped: String, val turned: String)

class PilotParts(val hands: PilotHands, val canvas: PilotCanvas, val tools: PilotTools<*>)

interface PilotListener {
    /** To Skydive. */
    fun send(message: String)

    /** Skydive has ordered something. */
    fun acted()

    /** Skydive is about to change something on the screen. */
    fun castMagic()

    fun wrote(text: String)

    /** Skydive has done something and waits for a picture of it. */
    fun awaitPicture()

    /** What isn't about the screen. */
    fun passOn(message: String)

    fun hungUp()
}

/**
 * Does what Skydive says and answers. [seconds] is the computer's or phone's own time for its
 * reports. Main thread only.
 */
class PilotConversation(
    private val scope: CoroutineScope,
    private val parts: PilotParts,
    private val notes: PilotNotes,
    private val listener: PilotListener,
    now: () -> Long,
    private val seconds: () -> Double
) {
    private val runner = PilotRunner(scope, parts.hands, parts.canvas, Reports(), now)

    /** Whether Skydive is doing something, or holds a key or a button down. */
    val isActing get() = runner.isBusy || parts.hands.isHolding

    fun start() = runner.start()

    fun stop() = runner.stop()

    /** [uptimeOf] converts the time of a picture, see [PictureClock]. */
    fun receive(message: String, uptimeOf: (Long) -> Long) {
        when (val event = readSkydiveEvent(message, uptimeOf)) {
            is SkydiveEvent.Commands -> obey(event.orders)
            is SkydiveEvent.ToolCall if event.name in PilotTools.NAMES -> use(event)
            else -> listener.passOn(message)
        }
    }

    /**
     * The user has taken over before Skydive could begin with [message]. Call [userTouched] after it.
     */
    fun refuse(message: String) {
        when (val event = readSkydiveEvent(message, uptimeOf = { it })) {
            is SkydiveEvent.Commands -> obey(event.orders)

            is SkydiveEvent.ToolCall if event.name in PilotTools.NAMES -> {
                val answer = ToolAnswer(isDone = false, notes.takenOver)
                listener.send(toolResultEvent(event.callId, answer))
            }

            else -> listener.passOn(message)
        }
    }

    fun userTouched() {
        val isTakenOver = isActing
        if (isTakenOver) runner.drop(Miss.TAKEN_OVER)
        val hadInk = runner.contentMoved()
        when {
            isTakenOver -> listener.send(noteEvent(notes.takenOver))
            hadInk -> listener.send(noteEvent(notes.wiped))
        }
    }

    /** Nothing that Skydive has ordered so far goes on. */
    fun startOver() {
        if (isActing) runner.drop(Miss.OUTDATED)
    }

    fun displayTurned() {
        if (runner.contentMoved()) listener.send(noteEvent(notes.turned))
    }

    private fun obey(orders: List<Order>) {
        if (orders.isEmpty()) return
        listener.acted()
        runner.take(orders)
    }

    private fun use(call: SkydiveEvent.ToolCall) {
        listener.acted()
        if (call.name in PilotTools.CHANGING) listener.castMagic()
        val _ = scope.launch {
            val answer = parts.tools.use(call.name, call.argument)
            listener.send(toolResultEvent(call.callId, answer))
            listener.awaitPicture()
        }
    }

    private inner class Reports : PilotReports {
        override fun acts() = listener.castMagic()

        override fun report(results: List<OrderResult>, held: Set<String>) {
            listener.send(resultsEvent(results, held, seconds()))
            listener.awaitPicture()
        }

        override fun wrote(text: String) = listener.wrote(text)

        override fun hungUp() = listener.hungUp()
    }
}
