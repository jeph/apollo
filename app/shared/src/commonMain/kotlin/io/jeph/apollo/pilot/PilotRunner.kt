package io.jeph.apollo.pilot

import io.jeph.apollo.control.PicturePoint
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch

private const val LONGEST_SLEEP_MS = 10_000L

interface PilotCanvas {
    fun point(at: PicturePoint)

    fun show(marks: List<InkMark>)

    /** Returns whether to touch [at], once the user agrees or the time is up. */
    suspend fun confirm(confirm: SkydiveCommand.Confirm, at: PicturePoint): Boolean

    fun cancelConfirm()
}

interface PilotReports {
    /** Skydive is about to change something on the screen. */
    fun acts()

    fun report(results: List<OrderResult>, held: Set<String>)

    fun wrote(text: String)

    fun hungUp()
}

/** Carries out what Skydive orders, one thing after another. Main thread only. */
class PilotRunner(
    private val scope: CoroutineScope,
    private val hands: PilotHands,
    private val canvas: PilotCanvas,
    private val reports: PilotReports,
    now: () -> Long
) {
    private val board = InkBoard(canvas::show, reports::wrote)
    private val queue = OrderQueue(now)

    /** What the user declined, along with everything that was ordered before they did. */
    private val declined = HashSet<String>()

    /** What became of the orders that Skydive hasn't heard about yet. */
    private val results = mutableListOf<OrderResult>()
    private var worker: Job? = null
    val isBusy get() = queue.ids.isNotEmpty()

    fun start() {
        worker = scope.launch {
            while (true) run(queue.next() ?: return@launch drop(Miss.OUTDATED))
        }
    }

    fun stop() {
        worker?.cancel()
        worker = null
        hands.letGo()
    }

    fun take(orders: List<Order>) {
        if (orders.any { it.command == SkydiveCommand.CancelConfirm }) canvas.cancelConfirm()
        if (orders.any(queue::isOverruledBy)) drop(Miss.OUTDATED)
        queue.add(orders)
    }

    /** The user wants the screen. */
    fun interrupt() = drop(Miss.TAKEN_OVER)

    /** Whatever hasn't been done yet. */
    private fun drop(why: Miss) {
        worker?.cancel()
        hands.letGo()
        queue.clear().mapTo(results) { OrderResult(it, Verdict.Skipped(why)) }
        report(held = emptySet())
        declined.clear()
        start()
    }

    /** The user or the display moved things. Returns whether that wiped any ink. */
    fun contentMoved(): Boolean {
        hands.contentMoved()
        return board.wipe()
    }

    private suspend fun run(batch: List<Order>) {
        var hasMissed = false
        batch.forEach { order ->
            val verdict = when {
                !order.command.actsOnScreen -> carryOut(order)
                order.id in declined -> Verdict.Skipped(Miss.DECLINED)
                hasMissed -> Verdict.Skipped(Miss.EARLIER_FAILED)
                else -> carryOut(order)
            }
            // What can't be interrupted ends after everything was dropped and reported.
            currentCoroutineContext().ensureActive()
            if (verdict is Verdict.Skipped) hands.letGo()
            queue.finish(order.id)
            declined -= order.id
            hasMissed = hasMissed || verdict is Verdict.Missed
            // Skydive refuses to hear that a confirmed click was done. It sees that in the picture.
            val isKnown = order.command is SkydiveCommand.Confirm && verdict == Verdict.Done
            if (!isKnown) results += OrderResult(order.id, verdict)
        }
        report(hands.held.toSet())
    }

    private fun report(held: Set<String>) {
        if (results.isEmpty()) return
        reports.report(results.toList(), held)
        results.clear()
    }

    private suspend fun carryOut(order: Order): Verdict {
        val command = order.command
        val isStale = command.aims && order.wasSeenBefore(hands.movedAt)
        if (!isStale && command.changesScreen) reports.acts()
        return when (val miss = if (isStale) Miss.STALE else act(command)) {
            null -> Verdict.Done
            Miss.DECLINED -> Verdict.Skipped(miss)
            else -> Verdict.Missed(miss)
        }
    }

    private suspend fun act(command: SkydiveCommand): Miss? = when (command) {
        is SkydiveCommand.OnScreen -> hands.act(command)

        is SkydiveCommand.Sleep -> done {
            hands.rest(command.ms)
            queue.pausing { delay(command.ms.coerceIn(0, LONGEST_SLEEP_MS)) }
        }

        is SkydiveCommand.Draw -> board.draw(command.ink)

        SkydiveCommand.Wipe -> done { board.wipe() }

        SkydiveCommand.HangUp -> done { reports.hungUp() }

        SkydiveCommand.Stop, SkydiveCommand.CancelConfirm -> null

        is SkydiveCommand.Confirm -> confirm(command)

        is SkydiveCommand.Unknown -> Miss.UNSUPPORTED
    }

    private suspend fun confirm(confirm: SkydiveCommand.Confirm): Miss? {
        hands.move(confirm.x, confirm.y)
        val movedBefore = hands.movedAt
        val mayGoOn = queue.pausing { canvas.confirm(confirm, hands.pointer) }
        if (!mayGoOn) declined += queue.ids
        return when {
            !mayGoOn -> Miss.DECLINED

            hands.movedAt != movedBefore -> Miss.STALE

            else -> {
                reports.acts()
                hands.click()
            }
        }
    }
}

/** For what can't go wrong. */
inline fun done(act: () -> Unit): Miss? {
    act()
    return null
}

/** Whether it depends on where something is in the picture. */
private val SkydiveCommand.aims
    get() = this is SkydiveCommand.Click || this == SkydiveCommand.Grab

private val SkydiveCommand.worksOnApp
    get() = aims || this is SkydiveCommand.Scroll || this is SkydiveCommand.Type ||
        this is SkydiveCommand.Press || this is SkydiveCommand.Shortcut

private val SkydiveCommand.actsOnScreen
    get() = worksOnApp || this is SkydiveCommand.HoldKey || this == SkydiveCommand.Release ||
        this is SkydiveCommand.Confirm

/** At once, unlike a confirmation. */
private val SkydiveCommand.changesScreen get() = worksOnApp || this is SkydiveCommand.Draw
