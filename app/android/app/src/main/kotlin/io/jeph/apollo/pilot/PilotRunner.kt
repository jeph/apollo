package io.jeph.apollo.pilot

import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.TouchManner
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private const val LONGEST_SLEEP_MS = 10_000L

internal interface PilotHands {
    /** All of them return null once it is done. */
    suspend fun touch(from: PicturePoint, to: PicturePoint, manner: TouchManner): Miss?

    /** Moves the content by that much and waits until it rests. */
    suspend fun scroll(at: PicturePoint, dx: Int, dy: Int): Miss?

    suspend fun type(text: String): Miss?

    suspend fun press(key: String, held: Set<String>): Miss?

    /** Waits until nothing on the screen moves any more. */
    suspend fun awaitRest()
}

internal interface PilotCanvas {
    fun point(at: PicturePoint)

    fun show(marks: List<InkMark>)

    /** Returns whether to touch [at], once the user agrees or the time is up. */
    suspend fun confirm(confirm: SkydiveCommand.Confirm, at: PicturePoint): Boolean

    fun cancelConfirm()
}

internal interface PilotReports {
    /** Skydive is about to change something on the screen. */
    fun acts()

    fun report(results: List<OrderResult>, held: Set<String>)

    fun wrote(text: String)

    fun hungUp()
}

/** Carries out what Skydive orders, one thing after another. Main thread only. */
internal class PilotRunner(
    private val scope: CoroutineScope,
    picture: PictureFrame,
    private val hands: PilotHands,
    private val canvas: PilotCanvas,
    private val reports: PilotReports,
    now: () -> Long
) {
    private val finger = PilotFinger(picture, hands, canvas, now)
    private val board = InkBoard(canvas, reports)
    private val held = linkedSetOf<String>()
    private val waiting = LinkedHashSet<String>()

    /** What the user declined, along with everything that was ordered before they did. */
    private val declined = HashSet<String>()
    private var batches = Channel<List<Order>>(Channel.UNLIMITED)
    private var worker: Job? = null
    val isBusy get() = waiting.isNotEmpty()

    fun start() {
        worker = scope.launch {
            for (batch in batches) run(batch)
        }
    }

    fun stop() {
        worker?.cancel()
        worker = null
        letGo()
    }

    fun take(orders: List<Order>) {
        if (orders.any { it.command == SkydiveCommand.CancelConfirm }) canvas.cancelConfirm()
        waiting += orders.map { it.id }
        batches.trySend(orders)
    }

    /** The user wants the screen: drops whatever hasn't been done yet. */
    fun interrupt() {
        worker?.cancel()
        batches = Channel(Channel.UNLIMITED)
        letGo()
        if (waiting.isNotEmpty()) {
            val dropped = Verdict.Skipped(Miss.TAKEN_OVER)
            reports.report(waiting.map { OrderResult(it, dropped) }, emptySet())
        }
        waiting.clear()
        declined.clear()
        start()
    }

    /** The user or the display moved things. Returns whether that wiped any ink. */
    fun contentMoved(): Boolean {
        finger.contentMoved()
        return board.wipe()
    }

    private fun letGo() {
        finger.letGo()
        held.clear()
    }

    private suspend fun run(batch: List<Order>) {
        var hasMissed = false
        val results = batch.mapNotNull { order ->
            val verdict = when {
                !order.command.actsOnScreen -> carryOut(order)
                order.id in declined -> Verdict.Skipped(Miss.DECLINED)
                hasMissed -> Verdict.Skipped(Miss.EARLIER_FAILED)
                else -> carryOut(order)
            }
            waiting -= order.id
            declined -= order.id
            hasMissed = hasMissed || verdict is Verdict.Missed
            // Skydive refuses to hear that a confirmed click was done. It sees that in the picture.
            val isKnown = order.command is SkydiveCommand.Confirm && verdict == Verdict.Done
            if (isKnown) null else OrderResult(order.id, verdict)
        }
        if (results.isNotEmpty()) reports.report(results, held.toSet())
    }

    private suspend fun carryOut(order: Order): Verdict {
        val command = order.command
        val isStale = command.aims && order.seenAt != null && order.seenAt < finger.movedAt
        if (!isStale && command.changesScreen) reports.acts()
        return when (val miss = if (isStale) Miss.STALE else act(command)) {
            null -> Verdict.Done
            Miss.DECLINED -> Verdict.Skipped(miss)
            else -> Verdict.Missed(miss)
        }
    }

    private suspend fun act(command: SkydiveCommand): Miss? = when (command) {
        is SkydiveCommand.Pointing -> {
            if (command == SkydiveCommand.Release) held.clear()
            finger.act(command)
        }

        is SkydiveCommand.HoldKey -> done { held += command.key }

        is SkydiveCommand.Press -> hands.press(command.key, held.toSet())

        is SkydiveCommand.Type -> hands.type(command.text)

        is SkydiveCommand.Sleep -> done {
            finger.rest(command.ms)
            delay(command.ms.coerceIn(0, LONGEST_SLEEP_MS))
        }

        is SkydiveCommand.Draw -> board.draw(command.ink)

        SkydiveCommand.Wipe -> done { board.wipe() }

        SkydiveCommand.HangUp -> done { reports.hungUp() }

        SkydiveCommand.Rest, SkydiveCommand.CancelConfirm -> null

        is SkydiveCommand.Confirm -> confirm(command)

        is SkydiveCommand.Unknown -> Miss.UNSUPPORTED
    }

    private suspend fun confirm(confirm: SkydiveCommand.Confirm): Miss? {
        finger.move(confirm.x, confirm.y)
        val movedBefore = finger.movedAt
        val mayGoOn = canvas.confirm(confirm, finger.pointer)
        if (!mayGoOn) declined += waiting
        return when {
            !mayGoOn -> Miss.DECLINED

            finger.movedAt != movedBefore -> Miss.STALE

            else -> {
                reports.acts()
                finger.tap()
            }
        }
    }
}

/** For what can't go wrong. */
internal inline fun done(act: () -> Unit): Miss? {
    act()
    return null
}

/** Whether it depends on where something is in the picture. */
private val SkydiveCommand.aims
    get() = this is SkydiveCommand.Click || this == SkydiveCommand.Grab

private val SkydiveCommand.worksOnApp
    get() = aims || this is SkydiveCommand.Scroll || this is SkydiveCommand.Type ||
        this is SkydiveCommand.Press

private val SkydiveCommand.actsOnScreen
    get() = worksOnApp || this == SkydiveCommand.Release || this is SkydiveCommand.Confirm

/** At once, unlike a confirmation. */
private val SkydiveCommand.changesScreen get() = worksOnApp || this is SkydiveCommand.Draw
