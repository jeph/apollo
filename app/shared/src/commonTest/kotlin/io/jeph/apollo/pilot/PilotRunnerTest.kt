package io.jeph.apollo.pilot

import io.jeph.apollo.control.PicturePoint
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext

@OptIn(ExperimentalCoroutinesApi::class)
class PilotRunnerTest {
    private val hands = Hands()
    private val canvas = Canvas()
    private val reports = Reports()

    private fun runnerTest(test: suspend TestScope.(PilotRunner) -> Unit) = runTest {
        val runner = PilotRunner(backgroundScope, hands, canvas, reports) { currentTime }
        runner.start()
        test(runner)
    }

    private fun orders(vararg commands: SkydiveCommand, seenAt: Long? = null) =
        commands.mapIndexed { index, command -> Order("$index", seenAt, command) }

    private fun moveTo(x: Int, y: Int) = SkydiveCommand.Move(Step(x.toDouble()), Step(y.toDouble()))

    @Test
    fun shouldSkipTheRestOfABatchOnceSomethingFailed() = runnerTest { runner ->
        hands.miss = Miss.BLOCKED
        runner.take(
            orders(SkydiveCommand.Click(MouseButton.LEFT), SkydiveCommand.Type("secret"))
        )
        runCurrent()

        assertEquals(
            listOf("0 Missed(miss=BLOCKED)", "1 Skipped(why=EARLIER_FAILED)"),
            reports.log
        )
        assertEquals(1, hands.log.size)
    }

    @Test
    fun shouldDropWhatIsLeftWhenTheUserTakesOver() = runnerTest { runner ->
        runner.take(orders(SkydiveCommand.Sleep(1_000), SkydiveCommand.Type("late")))
        runCurrent()
        runner.drop(Miss.TAKEN_OVER)
        testScheduler.advanceTimeBy(2_000)
        runner.take(orders(SkydiveCommand.Type("new")))
        runCurrent()

        assertEquals(listOf("type new"), hands.log)
        assertEquals(
            listOf("0 Skipped(why=TAKEN_OVER)", "1 Skipped(why=TAKEN_OVER)", "0 Done"),
            reports.log
        )
    }

    @Test
    fun shouldIgnoreTextStillOnItsWayWhenTheUserTouchesTheScreen() = runnerTest { runner ->
        testScheduler.advanceTimeBy(500)
        runner.drop(Miss.TAKEN_OVER)
        testScheduler.advanceTimeBy(100)
        runner.take(listOf(Order("late", 499, SkydiveCommand.Type("old"))))
        runner.take(listOf(Order("fresh", 501, SkydiveCommand.Type("new"))))
        runner.take(listOf(Order("undated", null, SkydiveCommand.Press("enter"))))
        runCurrent()

        assertEquals(listOf("type new", "press enter"), hands.log)
        assertEquals(
            listOf("late Skipped(why=TAKEN_OVER)", "fresh Done", "undated Done"),
            reports.log
        )
    }

    @Test
    fun shouldNotTypeOrSendAfterAnOldClickOrQuestionInTheSameBatch() = runnerTest { runner ->
        testScheduler.advanceTimeBy(100)
        runner.drop(Miss.TAKEN_OVER)
        runner.take(
            listOf(
                Order("focus", 99, SkydiveCommand.Click(MouseButton.LEFT)),
                Order("type", null, SkydiveCommand.Type("late"))
            )
        )
        runner.take(
            listOf(Order("ask", 99, confirm), Order("send", null, SkydiveCommand.Press("enter")))
        )
        runCurrent()

        assertEquals(emptyList(), hands.log)
        assertEquals(
            listOf(
                "focus Skipped(why=TAKEN_OVER)",
                "type Skipped(why=EARLIER_FAILED)",
                "ask Skipped(why=TAKEN_OVER)",
                "send Skipped(why=EARLIER_FAILED)"
            ),
            reports.log
        )
    }

    @Test
    fun shouldUseTheLastTakeoverEvenAfterAFreshOrder() = runnerTest { runner ->
        testScheduler.advanceTimeBy(100)
        runner.drop(Miss.TAKEN_OVER)
        testScheduler.advanceTimeBy(100)
        runner.take(orders(SkydiveCommand.Type("first"), seenAt = 150))
        runCurrent()
        runner.drop(Miss.TAKEN_OVER)
        testScheduler.advanceTimeBy(5_000)
        runner.take(orders(SkydiveCommand.Type("second"), seenAt = 201))
        runner.take(orders(SkydiveCommand.Type("late"), seenAt = 199))
        runCurrent()

        assertEquals(listOf("type first", "type second"), hands.log)
        assertEquals(listOf("0 Done", "0 Done", "0 Skipped(why=TAKEN_OVER)"), reports.log)
    }

    @Test
    fun shouldRefuseOldInputWithoutMovingOrShowingAQuestion() = runnerTest { runner ->
        testScheduler.advanceTimeBy(500)
        runner.drop(Miss.TAKEN_OVER)
        runner.take(
            orders(
                moveTo(40, 70),
                SkydiveCommand.Grab,
                SkydiveCommand.Click(MouseButton.LEFT),
                SkydiveCommand.Scroll(0, -400),
                SkydiveCommand.HoldKey("cmd"),
                SkydiveCommand.Press("q"),
                SkydiveCommand.Shortcut("spotlight"),
                confirm,
                seenAt = 499
            )
        )
        runCurrent()

        assertEquals(emptyList(), hands.log)
        assertEquals(0, reports.acts)
        assertEquals((0..7).map { "$it Skipped(why=TAKEN_OVER)" }, reports.log)
    }

    @Test
    fun shouldStillReleaseAKeyAndHangUpOnAnOldPicture() = runnerTest { runner ->
        testScheduler.advanceTimeBy(100)
        runner.drop(Miss.TAKEN_OVER)
        testScheduler.advanceTimeBy(100)
        runner.take(orders(SkydiveCommand.HoldKey("shift"), seenAt = 150))
        runCurrent()
        runner.take(orders(SkydiveCommand.Release, SkydiveCommand.HangUp, seenAt = 99))
        runCurrent()

        assertEquals(emptySet(), hands.held)
        assertEquals(
            listOf("0 Done", "hung up", "0 Skipped(why=TAKEN_OVER)", "1 Done"),
            reports.log
        )
    }

    @Test
    fun shouldTellWhatWasDoneBeforeTheUserTookOver() = runnerTest { runner ->
        runner.take(
            orders(
                SkydiveCommand.Type("a"),
                SkydiveCommand.Sleep(1_000),
                SkydiveCommand.Type("b")
            )
        )
        runCurrent()
        runner.drop(Miss.TAKEN_OVER)
        runner.take(listOf(Order("new", null, SkydiveCommand.Type("c"))))
        runCurrent()

        assertEquals(
            listOf(
                "0 Done",
                "1 Skipped(why=TAKEN_OVER)",
                "2 Skipped(why=TAKEN_OVER)",
                "new Done"
            ),
            reports.log
        )
    }

    @Test
    fun shouldReportAStepOnlyOnceThatEndsAfterTheUserTookOver() = runnerTest { runner ->
        hands.takesMs = 100
        hands.isUnstoppable = true
        runner.take(orders(SkydiveCommand.Scroll(0, -400), SkydiveCommand.Sleep(1_000)))
        runCurrent()
        runner.drop(Miss.TAKEN_OVER)
        testScheduler.advanceTimeBy(101)
        runner.take(listOf(Order("new", null, SkydiveCommand.Type("c"))))
        testScheduler.advanceTimeBy(101)

        assertEquals(
            listOf("0 Skipped(why=TAKEN_OVER)", "1 Skipped(why=TAKEN_OVER)", "new Done"),
            reports.log
        )
    }

    @Test
    fun shouldNotHoldAKeyWhoseReleaseIsSkipped() = runnerTest { runner ->
        val hold = SkydiveCommand.HoldKey("cmd")
        val quit = arrayOf(SkydiveCommand.Press("q"), SkydiveCommand.Release)
        canvas.answer.complete(false)
        runner.take(orders(confirm, hold, *quit))
        runCurrent()
        runner.take(orders(hold, confirm, *quit))
        runCurrent()
        assertEquals(listOf("$hold"), hands.log)
        assertEquals(emptySet(), hands.held)

        hands.miss = Miss.BLOCKED
        runner.take(orders(SkydiveCommand.Click(MouseButton.LEFT), hold, *quit))
        runCurrent()
        assertEquals(2, hands.log.size)
        assertEquals(emptySet(), hands.held)
    }

    @Test
    fun shouldDropWhatHasWaitedTooLongAndThenCarryOutNewOrders() = runnerTest { runner ->
        hands.takesMs = 2_000
        listOf("a", "b", "c", "d").forEach {
            runner.take(listOf(Order(it, null, SkydiveCommand.Type(it))))
        }
        testScheduler.advanceTimeBy(4_001)
        runner.take(listOf(Order("new", null, SkydiveCommand.Type("new"))))
        testScheduler.advanceTimeBy(2_001)

        assertEquals(listOf("type a", "type b", "type new"), hands.log)
        assertEquals(
            listOf(
                "a Done",
                "b Done",
                "c Skipped(why=OUTDATED)",
                "d Skipped(why=OUTDATED)",
                "new Done"
            ),
            reports.log
        )
    }

    @Test
    fun shouldNotCountTheTimeThatSkydiveWantsToWait() = runnerTest { runner ->
        runner.take(listOf(Order("sleep", null, SkydiveCommand.Sleep(9_000))))
        runner.take(listOf(Order("type", null, SkydiveCommand.Type("after"))))
        testScheduler.advanceTimeBy(9_001)

        assertEquals(listOf("sleep Done", "type Done"), reports.log)
    }

    @Test
    fun shouldDropWhatWaitedTooLongAfterAPauseThatItArrivedIn() = runnerTest { runner ->
        hands.takesMs = 4_000
        runner.take(listOf(Order("sleep", null, SkydiveCommand.Sleep(9_000))))
        runner.take(listOf(Order("slow", null, SkydiveCommand.Type("slow"))))
        testScheduler.advanceTimeBy(8_000)
        runner.take(listOf(Order("late", null, SkydiveCommand.Type("late"))))
        testScheduler.advanceTimeBy(5_001)

        assertEquals(listOf("sleep Done", "slow Done", "late Skipped(why=OUTDATED)"), reports.log)
    }

    @Test
    fun shouldNotCountTheTimeThatTheUserTakesToConfirm() = runnerTest { runner ->
        runner.take(listOf(Order("confirm", null, confirm)))
        runner.take(listOf(Order("type", null, SkydiveCommand.Type("after"))))
        testScheduler.advanceTimeBy(5_000)
        canvas.answer.complete(true)
        runCurrent()

        assertEquals(listOf("click 642,936", "type after"), hands.log)
    }

    @Test
    fun shouldHangUpAheadOfWhatWasOrderedLongBefore() = runnerTest { runner ->
        hands.takesMs = 1_000
        runner.take(listOf(Order("a", 0, SkydiveCommand.Type("a"))))
        runner.take(listOf(Order("b", 0, SkydiveCommand.Type("b"))))
        testScheduler.advanceTimeBy(500)
        runner.take(listOf(Order("end", 1_001, SkydiveCommand.HangUp)))
        runCurrent()

        assertEquals(listOf("type a"), hands.log)
        assertEquals(
            listOf(
                "a Skipped(why=OUTDATED)",
                "b Skipped(why=OUTDATED)",
                "hung up",
                "end Done"
            ),
            reports.log
        )
    }

    @Test
    fun shouldFinishThePlanThatEndsWithHangingUp() = runnerTest { runner ->
        hands.takesMs = 1_000
        runner.take(listOf(Order("a", 0, SkydiveCommand.Type("a"))))
        runner.take(listOf(Order("b", 0, SkydiveCommand.Press("enter"))))
        runner.take(listOf(Order("end", 1_000, SkydiveCommand.HangUp)))
        testScheduler.advanceTimeBy(2_001)

        assertEquals(listOf("type a", "press enter"), hands.log)
        assertEquals(listOf("a Done", "b Done", "hung up", "end Done"), reports.log)
    }

    @Test
    fun shouldNotPressTheConfirmedPlaceOnceItWasStopped() = runnerTest { runner ->
        runner.take(listOf(Order("confirm", 0, confirm)))
        runCurrent()
        runner.take(listOf(Order("stop", 2_000, SkydiveCommand.Stop)))
        canvas.answer.complete(true)
        runCurrent()

        assertEquals(emptyList(), hands.log)
        assertEquals(listOf("confirm Skipped(why=OUTDATED)", "stop Done"), reports.log)
    }

    private val confirm =
        SkydiveCommand.Confirm(5_000, Step(642.0), Step(936.0), "send message")

    @Test
    fun shouldWithdrawOnlyTheQuestionAndWhatFollowedIt() = runnerTest { runner ->
        runner.take(orders(SkydiveCommand.Type("before"), confirm, SkydiveCommand.Press("enter")))
        runner.take(listOf(Order("withdraw", null, SkydiveCommand.CancelConfirm)))
        runner.take(listOf(Order("later", null, SkydiveCommand.Press("escape"))))
        canvas.answer.complete(true)
        runCurrent()

        assertEquals(listOf("type before", "press escape"), hands.log)
        assertEquals(
            listOf(
                "0 Done",
                "1 Skipped(why=DECLINED)",
                "2 Skipped(why=DECLINED)",
                "withdraw Done",
                "later Done"
            ),
            reports.log
        )
    }

    @Test
    fun shouldNotClickWhenWithdrawalBeatsTheAnswerBack() = runnerTest { runner ->
        runner.take(orders(confirm))
        runCurrent()
        canvas.answer.complete(true)
        runner.take(listOf(Order("withdraw", null, SkydiveCommand.CancelConfirm)))
        runCurrent()

        assertEquals(emptyList(), hands.log)
        assertEquals(listOf("0 Skipped(why=DECLINED)", "withdraw Done"), reports.log)
    }

    @Test
    fun shouldPressTheConfirmedPlaceOnlyOnceTheUserLetsIt() = runnerTest { runner ->
        runner.take(orders(confirm, SkydiveCommand.Type("next")))
        runCurrent()
        assertEquals(emptyList(), hands.log)

        canvas.answer.complete(true)
        runCurrent()
        assertEquals(listOf("click 642,936", "type next"), hands.log)
        assertEquals(listOf("1 Done"), reports.log)
    }

    @Test
    fun shouldNotAskAboutAPlaceInAnOldPicture() = runnerTest { runner ->
        val asked = Order("0", seenAt = 0, confirm)
        val _ = runner.contentMoved()
        runner.take(listOf(asked))
        runCurrent()

        assertEquals(listOf("0 Missed(miss=STALE)"), reports.log)
    }

    @Test
    fun shouldNotPressTheConfirmedPlaceIfTheScreenTurnedMeanwhile() = runnerTest { runner ->
        runner.take(orders(confirm))
        runCurrent()
        val _ = runner.contentMoved()
        canvas.answer.complete(true)
        runCurrent()

        assertEquals(emptyList(), hands.log)
        assertEquals(listOf("0 Missed(miss=STALE)"), reports.log)
    }

    @Test
    fun shouldDropEverythingOrderedBeforeTheUserDeclined() = runnerTest { runner ->
        runner.take(orders(confirm, SkydiveCommand.Type("next")))
        runner.take(listOf(Order("queued", null, SkydiveCommand.Press("enter"))))
        runCurrent()
        canvas.answer.complete(false)
        runCurrent()
        runner.take(listOf(Order("later", null, SkydiveCommand.Press("escape"))))
        runCurrent()

        assertEquals(listOf("press escape"), hands.log)
        assertEquals(
            listOf(
                "0 Skipped(why=DECLINED)",
                "1 Skipped(why=DECLINED)",
                "queued Skipped(why=DECLINED)",
                "later Done"
            ),
            reports.log
        )
    }

    @Test
    fun shouldShowAndReportWhatSkydiveWrites() = runnerTest { runner ->
        val ink = InkCommand(
            "text1",
            null,
            listOf(InkStep(Step(40.0), Step(120.0))),
            "green",
            null,
            "Done"
        )
        runner.take(orders(SkydiveCommand.Draw(ink), SkydiveCommand.Draw(ink.copy(text = null))))
        runCurrent()

        val expected = InkMark.Text(InkPoint(40.0, 120.0), "Done", "green", 26.0, null)
        assertEquals(listOf(expected), canvas.marks)
        assertEquals(listOf("wrote Done", "0 Done", "1 Done"), reports.log)
    }

    @Test
    fun shouldTellAboutEveryChangeItIsAboutToMake() = runnerTest { runner ->
        runner.take(
            orders(
                moveTo(300, 1000),
                SkydiveCommand.Grab,
                SkydiveCommand.Release,
                SkydiveCommand.Sleep(10),
                SkydiveCommand.Type("hi"),
                SkydiveCommand.Stop
            )
        )
        testScheduler.advanceTimeBy(1_000)

        assertEquals(2, reports.acts)
    }

    private class Hands : PilotHands {
        override val isHolding get() = held.isNotEmpty()
        val log = mutableListOf<String>()
        var miss: Miss? = null
        var takesMs = 0L
        var isUnstoppable = false
        override var pointer = PicturePoint(0, 0)
        override var movedAt = 0L
        override val held = mutableSetOf<String>()

        private suspend fun note(what: String): Miss? {
            log += what
            if (isUnstoppable) withContext(NonCancellable) { delay(takesMs) } else delay(takesMs)
            return miss
        }

        override suspend fun act(command: SkydiveCommand.OnScreen) = when (command) {
            is SkydiveCommand.Type -> note("type ${command.text}")
            is SkydiveCommand.Press -> note("press ${command.key}")
            is SkydiveCommand.HoldKey -> note("$command").also { held += command.key }
            SkydiveCommand.Release -> note("$command").also { letGo() }
            else -> note("$command")
        }

        override fun move(x: Step, y: Step) {
            pointer = PicturePoint(x.value.toInt(), y.value.toInt())
        }

        override suspend fun click() = note("click ${pointer.x},${pointer.y}")

        override fun rest(ms: Long) = Unit

        override fun contentMoved() {
            movedAt++
        }

        override fun letGo() = held.clear()
    }

    private class Canvas : PilotCanvas {
        var marks = emptyList<InkMark>()
        val answer = CompletableDeferred<Boolean>()

        override fun point(at: PicturePoint) = Unit

        override fun show(marks: List<InkMark>) {
            this.marks = marks
        }

        override suspend fun confirm(confirm: SkydiveCommand.Confirm, at: PicturePoint) =
            answer.await()

        override fun cancelConfirm() = Unit
    }

    private class Reports : PilotReports {
        val log = mutableListOf<String>()

        override fun report(results: List<OrderResult>, held: Set<String>) {
            log += results.map { "${it.id} ${it.verdict}" }
        }

        var acts = 0

        override fun acts() {
            acts++
        }

        override fun wrote(text: String) {
            log += "wrote $text"
        }

        override fun hungUp() {
            log += "hung up"
        }
    }
}
