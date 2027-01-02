package io.jeph.apollo.pilot

import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.TouchManner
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
class PilotFingerTest {
    private val phone = Phone()
    private val canvas = Canvas()
    private val reports = Reports()

    private fun runnerTest(test: suspend TestScope.(PilotRunner) -> Unit) = runTest {
        val picture = PictureFrame(700, 1500)
        val finger = PilotFinger(picture, phone, canvas::point) { currentTime }
        val runner = PilotRunner(backgroundScope, finger, canvas, reports) { currentTime }
        runner.start()
        test(runner)
    }

    private fun orders(vararg commands: SkydiveCommand, seenAt: Long? = null) =
        commands.mapIndexed { index, command -> Order("$index", seenAt, command) }

    private fun moveTo(x: Int, y: Int) = SkydiveCommand.Move(Step(x.toDouble()), Step(y.toDouble()))

    @Test
    fun shouldTapWhereThePointerIs() = runnerTest { runner ->
        runner.take(orders(moveTo(100, 200), SkydiveCommand.Click(MouseButton.LEFT)))
        runCurrent()

        assertEquals(listOf("TAP 100,200 100,200"), phone.log)
        assertEquals(listOf("0 Done", "1 Done"), reports.log)
    }

    @Test
    fun shouldKeepThePointerInsideThePicture() = runnerTest { runner ->
        runner.take(orders(moveTo(9_000, -5), SkydiveCommand.Click(MouseButton.RIGHT)))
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
    fun shouldPullTheContentLeftToShowWhatIsFurtherRight() = runnerTest { runner ->
        runner.take(orders(SkydiveCommand.Scroll(300, 0)))
        runCurrent()

        assertEquals(listOf("scroll -300,0"), phone.log)
    }

    @Test
    fun shouldRefuseATapChosenBeforeTheScreenStoppedScrolling() = runnerTest { runner ->
        val click = SkydiveCommand.Click(MouseButton.LEFT)
        runner.take(orders(SkydiveCommand.Scroll(0, -400), seenAt = 0))
        testScheduler.advanceTimeBy(SCROLL_TAKES_MS + 1)
        runner.take(orders(click, seenAt = SCROLL_TAKES_MS))
        runner.take(orders(click, seenAt = SCROLL_TAKES_MS + 200))
        runCurrent()

        assertEquals(listOf("scroll 0,-400", "TAP 350,750 350,750"), phone.log)
        assertEquals(listOf("0 Done", "0 Missed(miss=STALE)", "0 Done"), reports.log)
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

    @Test
    fun shouldForgetADragAndKeysWhenTheUserTouchesBetweenBatches() = runnerTest { runner ->
        runner.take(orders(SkydiveCommand.Grab, SkydiveCommand.HoldKey("shift")))
        runCurrent()
        testScheduler.advanceTimeBy(100)
        runner.drop(Miss.TAKEN_OVER)
        runner.take(orders(SkydiveCommand.Press("a"), seenAt = 100))
        runCurrent()
        runner.take(orders(SkydiveCommand.Release, seenAt = 100))
        runCurrent()

        assertEquals(listOf("press a"), phone.log)
        assertEquals(listOf("0 Done", "1 Done", "0 Done", "0 Done"), reports.log)
    }

    @Test
    fun shouldNotTurnANewGripIntoATapOnAnOldRelease() = runnerTest { runner ->
        testScheduler.advanceTimeBy(100)
        runner.drop(Miss.TAKEN_OVER)
        testScheduler.advanceTimeBy(200)
        runner.take(orders(SkydiveCommand.Grab, seenAt = 300))
        runCurrent()
        runner.take(orders(SkydiveCommand.Release, seenAt = 99))
        runCurrent()

        assertEquals(emptyList<String>(), phone.log)
        assertEquals(listOf("0 Done", "0 Skipped(why=TAKEN_OVER)"), reports.log)
    }

    @Test
    fun shouldCancelANewGripInsteadOfDroppingItWhenAnOldReleaseArrives() = runnerTest { runner ->
        testScheduler.advanceTimeBy(100)
        runner.drop(Miss.TAKEN_OVER)
        testScheduler.advanceTimeBy(200)
        runner.take(orders(SkydiveCommand.Grab, moveTo(100, 200), seenAt = 300))
        runCurrent()
        runner.take(orders(SkydiveCommand.Release, seenAt = 99))
        runCurrent()
        runner.take(orders(SkydiveCommand.Release, seenAt = 300))
        runCurrent()

        assertEquals(emptyList<String>(), phone.log)
        assertEquals(
            listOf("0 Done", "1 Done", "0 Skipped(why=TAKEN_OVER)", "0 Done"),
            reports.log
        )
    }

    @Test
    fun shouldRefuseATapThatWasChosenBeforeTheUserMovedThings() = runnerTest { runner ->
        val _ = runner.contentMoved()
        runner.take(orders(SkydiveCommand.Click(MouseButton.LEFT), seenAt = currentTime))
        runCurrent()

        assertEquals(emptyList<String>(), phone.log)
        assertEquals(listOf("0 Missed(miss=STALE)"), reports.log)
    }

    private class Phone : FingerTouches {
        val log = mutableListOf<String>()

        private fun note(what: String): Miss? {
            log += what
            return null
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
        override fun point(at: PicturePoint) = Unit

        override fun show(marks: List<InkMark>) = Unit

        override suspend fun confirm(confirm: SkydiveCommand.Confirm, at: PicturePoint) = true

        override fun cancelConfirm() = Unit
    }

    private class Reports : PilotReports {
        val log = mutableListOf<String>()

        override fun report(results: List<OrderResult>, held: Set<String>) {
            log += results.map { "${it.id} ${it.verdict}" }
        }

        override fun acts() = Unit

        override fun wrote(text: String) = Unit

        override fun hungUp() = Unit
    }
}
