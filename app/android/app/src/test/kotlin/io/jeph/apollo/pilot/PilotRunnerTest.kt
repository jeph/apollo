package io.jeph.apollo.pilot

import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.TouchManner
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

private const val SCROLL_TAKES_MS = 500L

@OptIn(ExperimentalCoroutinesApi::class)
class PilotRunnerTest {
    private val phone = Phone()
    private val canvas = Canvas()
    private val reports = Reports()

    private fun runnerTest(test: suspend TestScope.(PilotRunner) -> Unit) = runTest {
        val picture = PictureFrame(700, 1500)
        val runner = PilotRunner(backgroundScope, picture, phone, canvas, reports) { currentTime }
        runner.start()
        test(runner)
    }

    private fun orders(vararg commands: SkydiveCommand, seenAt: Long? = null) =
        commands.mapIndexed { index, command -> Order("$index", seenAt, command) }

    private fun moveTo(x: Int, y: Int) = SkydiveCommand.Move(Step(x.toDouble()), Step(y.toDouble()))

    @Test
    fun shouldTapWhereThePointerIs() = runnerTest { runner ->
        runner.take(orders(moveTo(100, 200), SkydiveCommand.Click(isSecondary = false)))
        runCurrent()

        assertEquals(listOf("TAP 100,200 100,200"), phone.log)
        assertEquals(listOf("0 Done", "1 Done"), reports.log)
    }

    @Test
    fun shouldKeepThePointerInsideThePicture() = runnerTest { runner ->
        runner.take(orders(moveTo(9_000, -5), SkydiveCommand.Click(isSecondary = true)))
        runCurrent()

        assertEquals(listOf("LONG_PRESS 699,0 699,0"), phone.log)
    }

    @Test
    fun shouldSwipeFromTheGrabToTheRelease() = runnerTest { runner ->
        runner.take(
            orders(
                moveTo(300, 1000),
                SkydiveCommand.Grab,
                SkydiveCommand.Move(Step(0.0, isRelative = true), Step(-600.0, isRelative = true)),
                SkydiveCommand.Release
            )
        )
        runCurrent()

        assertEquals("SWIPE 300,1000 300,400", phone.log.single())
    }

    @Test
    fun shouldPickUpWhatItRestsOnBeforeMoving() = runnerTest { runner ->
        runner.take(
            orders(
                moveTo(300, 1000),
                SkydiveCommand.Grab,
                SkydiveCommand.Sleep(700),
                moveTo(300, 400),
                SkydiveCommand.Release
            )
        )
        testScheduler.advanceTimeBy(701)

        assertEquals("DRAG 300,1000 300,400", phone.log.single())
    }

    @Test
    fun shouldRefuseATapChosenBeforeTheScreenStoppedScrolling() = runnerTest { runner ->
        val click = SkydiveCommand.Click(isSecondary = false)
        runner.take(orders(SkydiveCommand.Scroll(0, -400), seenAt = 0))
        testScheduler.advanceTimeBy(SCROLL_TAKES_MS + 1)
        runner.take(orders(click, seenAt = SCROLL_TAKES_MS))
        runner.take(orders(click, seenAt = SCROLL_TAKES_MS + 200))
        runCurrent()

        assertEquals(listOf("scroll 0,-400", "TAP 350,750 350,750"), phone.log)
        assertEquals(listOf("0 Done", "0 Missed(miss=STALE)", "0 Done"), reports.log)
    }

    @Test
    fun shouldSkipTheRestOfABatchOnceSomethingFailed() = runnerTest { runner ->
        phone.miss = Miss.BLOCKED
        runner.take(
            orders(SkydiveCommand.Click(isSecondary = false), SkydiveCommand.Type("secret"))
        )
        runCurrent()

        assertEquals(
            listOf("0 Missed(miss=BLOCKED)", "1 Skipped(why=EARLIER_FAILED)"),
            reports.log
        )
        assertEquals(1, phone.log.size)
    }

    @Test
    fun shouldDropWhatIsLeftWhenTheUserTakesOver() = runnerTest { runner ->
        runner.take(orders(SkydiveCommand.Sleep(1_000), SkydiveCommand.Type("late")))
        runCurrent()
        runner.interrupt()
        testScheduler.advanceTimeBy(2_000)
        runner.take(orders(SkydiveCommand.Type("new")))
        runCurrent()

        assertEquals(listOf("type new"), phone.log)
        assertEquals(
            listOf("0 Skipped(why=TAKEN_OVER)", "1 Skipped(why=TAKEN_OVER)", "0 Done"),
            reports.log
        )
    }

    @Test
    fun shouldDropWhatHasWaitedTooLongAndThenCarryOutNewOrders() = runnerTest { runner ->
        phone.takesMs = 2_000
        listOf("a", "b", "c", "d").forEach {
            runner.take(listOf(Order(it, null, SkydiveCommand.Type(it))))
        }
        testScheduler.advanceTimeBy(4_001)
        runner.take(listOf(Order("new", null, SkydiveCommand.Type("new"))))
        testScheduler.advanceTimeBy(2_001)

        assertEquals(listOf("type a", "type b", "type new"), phone.log)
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
        phone.takesMs = 4_000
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

        assertEquals(listOf("TAP 642,936 642,936", "type after"), phone.log)
    }

    @Test
    fun shouldHangUpAheadOfWhatWasOrderedLongBefore() = runnerTest { runner ->
        phone.takesMs = 1_000
        runner.take(listOf(Order("a", 0, SkydiveCommand.Type("a"))))
        runner.take(listOf(Order("b", 0, SkydiveCommand.Type("b"))))
        testScheduler.advanceTimeBy(500)
        runner.take(listOf(Order("end", 1_001, SkydiveCommand.HangUp)))
        runCurrent()

        assertEquals(listOf("type a"), phone.log)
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
        phone.takesMs = 1_000
        runner.take(listOf(Order("a", 0, SkydiveCommand.Type("a"))))
        runner.take(listOf(Order("b", 0, SkydiveCommand.Press("enter"))))
        runner.take(listOf(Order("end", 1_000, SkydiveCommand.HangUp)))
        testScheduler.advanceTimeBy(2_001)

        assertEquals(listOf("type a", "press enter"), phone.log)
        assertEquals(listOf("a Done", "b Done", "hung up", "end Done"), reports.log)
    }

    @Test
    fun shouldNotPressTheConfirmedPlaceOnceItWasStopped() = runnerTest { runner ->
        runner.take(listOf(Order("confirm", 0, confirm)))
        runCurrent()
        runner.take(listOf(Order("stop", 2_000, SkydiveCommand.Stop)))
        canvas.answer.complete(true)
        runCurrent()

        assertEquals(emptyList<String>(), phone.log)
        assertEquals(listOf("confirm Skipped(why=OUTDATED)", "stop Done"), reports.log)
    }

    @Test
    fun shouldLetGoOfADragThatWasStopped() = runnerTest { runner ->
        runner.take(
            listOf(
                Order("grab", 0, SkydiveCommand.Grab),
                Order("sleep", 0, SkydiveCommand.Sleep(5_000))
            )
        )
        runCurrent()
        runner.take(listOf(Order("stop", 2_000, SkydiveCommand.Stop)))
        runner.take(listOf(Order("release", 0, SkydiveCommand.Release)))
        runCurrent()

        assertEquals(emptyList<String>(), phone.log)
    }

    private val confirm =
        SkydiveCommand.Confirm(5_000, Step(642.0), Step(936.0), "send message")

    @Test
    fun shouldPressTheConfirmedPlaceOnlyOnceTheUserLetsIt() = runnerTest { runner ->
        runner.take(orders(confirm, SkydiveCommand.Type("next")))
        runCurrent()
        assertEquals(emptyList<String>(), phone.log)

        canvas.answer.complete(true)
        runCurrent()
        assertEquals(listOf("TAP 642,936 642,936", "type next"), phone.log)
        assertEquals(listOf("1 Done"), reports.log)
    }

    @Test
    fun shouldRefuseATapThatWasChosenBeforeTheUserMovedThings() = runnerTest { runner ->
        val _ = runner.contentMoved()
        runner.take(orders(SkydiveCommand.Click(isSecondary = false), seenAt = currentTime))
        runCurrent()

        assertEquals(emptyList<String>(), phone.log)
        assertEquals(listOf("0 Missed(miss=STALE)"), reports.log)
    }

    @Test
    fun shouldNotPressTheConfirmedPlaceIfTheScreenTurnedMeanwhile() = runnerTest { runner ->
        runner.take(orders(confirm))
        runCurrent()
        val _ = runner.contentMoved()
        canvas.answer.complete(true)
        runCurrent()

        assertEquals(emptyList<String>(), phone.log)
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

        assertEquals(listOf("press escape"), phone.log)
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

    private class Phone : PilotHands {
        val log = mutableListOf<String>()
        var miss: Miss? = null
        var takesMs = 0L

        private suspend fun note(what: String): Miss? {
            log += what
            delay(takesMs)
            return miss
        }

        override suspend fun touch(from: PicturePoint, to: PicturePoint, manner: TouchManner) =
            note("$manner ${from.x},${from.y} ${to.x},${to.y}")

        override suspend fun scroll(at: PicturePoint, dx: Int, dy: Int) = note("scroll $dx,$dy")

        override suspend fun type(text: String) = note("type $text")

        override suspend fun press(key: String, held: Set<String>) =
            note("press ${(held + key).joinToString("+")}")

        override suspend fun awaitRest() = delay(SCROLL_TAKES_MS)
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
