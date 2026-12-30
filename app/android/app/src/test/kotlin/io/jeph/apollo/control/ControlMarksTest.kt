package io.jeph.apollo.control

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class ControlMarksTest {
    private fun TestScope.markedDevice(): FakeDevice = deviceAfterListing().also {
        it.marks.told.clear()
    }

    @Test
    fun shouldShowTheTargetForAMomentBeforeItActs() = runTest {
        val device = markedDevice()

        val _ = device.perform(TAP_OPEN)
        advanceTimeBy(MarkTiming.LEAD_MS)
        val meanwhile = device.hands.done.toList() to device.marks.told.toList()
        advanceUntilIdle()

        assertEquals(emptyList<String>() to listOf("announce"), meanwhile)
        assertEquals(
            listOf("click Open") to listOf("announce", "begin", "done"),
            device.hands.done to device.marks.told
        )
    }

    @Test
    fun shouldActAtOnceWhenThereIsNothingToShow() = runTest {
        val device = markedDevice()

        val _ = device.perform(HOME_KEY)
        runCurrent()

        assertEquals(
            listOf("press HOME") to emptyList<String>(),
            device.hands.done to device.marks.told
        )
        advanceUntilIdle()
    }

    @Test
    fun shouldTakeTheMarkAwayWithoutActingWhenTheTargetGoesMeanwhile() = runTest {
        val device = markedDevice()
        device.marks.onAnnounced = { device.show(button("Delete")) }

        val answers = device.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(
            listOf(
                ControlOutcome.Refused(
                    AndroidControlError.STALE,
                    SCREEN_CHANGED,
                    ScreenDescription("Mail", "[2] button \"Delete\"")
                )
            ),
            answers
        )
        assertEquals(
            emptyList<String>() to listOf("announce", "gone"),
            device.hands.done to device.marks.told
        )
    }

    @Test
    fun shouldTakeTheMarkAwayWhenTheTargetIsNoLongerInSight() {
        val marks = FakeMarks()
        val announcement = Announcement(marks)

        val _ = announcement.covers(Mark.Spot(ScreenPoint(50, 60), TouchManner.TAP))
        val mayAct = announcement.covers(null)

        assertEquals(true to listOf("announce", "gone"), mayAct to marks.told)
    }

    @Test
    fun shouldFollowATargetThatMovesMeanwhile() = runTest {
        val device = markedDevice()
        device.marks.onAnnounced = { device.show(button("Open", bounds = row(5))) }
        var shown: Mark? = null
        device.hands.answer = {
            shown = device.marks.announced
            Attempt.Done
        }

        val _ = device.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(row(5), (shown as Mark.Outline).area)
        assertEquals(listOf("announce", "begin", "done"), device.marks.told)
    }

    @Test
    fun shouldAnnounceTheTargetAgainAfterThePauseOfAUserWhoTouchedTheScreen() = runTest {
        val device = markedDevice()
        device.marks.onAnnounced = {
            device.marks.onAnnounced = {}
            device.control.userTouched()
        }

        val _ = device.perform(TAP_OPEN)
        advanceTimeBy(5_000)
        val whilePaused = device.hands.done.toList() to device.marks.told.toList()
        device.control.resume()
        advanceUntilIdle()

        assertEquals(emptyList<String>() to listOf("announce", "gone"), whilePaused)
        assertEquals(
            listOf("click Open") to listOf("announce", "gone", "announce", "begin", "done"),
            device.hands.done to device.marks.told
        )
    }

    @Test
    fun shouldTakeTheMarkAwayWhenTheUserStopsHermesBeforeItActs() = runTest {
        val device = markedDevice()

        val _ = device.perform(TAP_OPEN)
        runCurrent()
        device.control.finish(AndroidControlError.STOPPED)
        advanceUntilIdle()

        assertEquals(
            emptyList<String>() to listOf("announce", "gone"),
            device.hands.done to device.marks.told
        )
        device.assertNothingLeft()
    }

    @Test
    fun shouldNotShowAnActionAsDoneThatTheAppRefused() = runTest {
        val device = markedDevice()
        device.hands.answer = { Attempt.Refused("No.") }

        val _ = device.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(listOf("announce", "begin", "gone"), device.marks.told)
    }

    @Test
    fun shouldTakeTheMarkAwayWhenTheAppNeverAnswers() = runTest {
        val device = markedDevice()
        device.hands.neverAnswer()

        val _ = device.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(listOf("announce", "begin", "gone"), device.marks.told)
    }

    @Test
    fun shouldGlowAfterALookButNeverInThePicture() = runTest {
        val withPicture = FakeDevice(this)
        val listOnly = FakeDevice(this)
        val _ = withPicture.look()
        val _ = listOnly.describe()
        advanceUntilIdle()

        assertEquals(
            listOf("wipe", "glow") to listOf("glow"),
            withPicture.marks.told to listOnly.marks.told
        )
    }

    @Test
    fun shouldNotGlowWithoutAnythingSeen() = runTest {
        val device = FakeDevice(this)
        device.eyes.windows = emptyList()

        val _ = device.describe()
        advanceUntilIdle()

        assertEquals(emptyList<String>(), device.marks.told)
    }
}
