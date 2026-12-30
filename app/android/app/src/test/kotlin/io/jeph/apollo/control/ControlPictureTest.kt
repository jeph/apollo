package io.jeph.apollo.control

import io.jeph.apollo.assistant.CaptureFailure
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

private const val LOOKING = "Looking at the screen"
private val TAP_PLACE =
    AndroidAction.Tap(TapTarget.Point(PicturePoint(350, 700)), TapGesture.TAP)

@OptIn(ExperimentalCoroutinesApi::class)
class ControlPictureTest {
    private fun TestScope.look(device: FakeDevice) {
        val _ = device.look()
        runCurrent()
    }

    private fun TestScope.deviceInSession(): FakeDevice {
        val device = deviceAfterListing()
        val _ = device.perform(HOME_KEY)
        advanceUntilIdle()
        return device
    }

    @Test
    fun shouldKeepThePillThroughoutALook() = runTest {
        val device = deviceInSession()
        device.camera.answer = {
            delay(400)
            PICTURE
        }

        val lists = device.describe()
        val pictures = device.takePicture()
        val whenAsked = device.display.shown
        advanceTimeBy(200)
        val duringPicture = device.display.shown
        advanceUntilIdle()

        assertEquals(listOf(LOOKING, LOOKING), listOf(whenAsked, duringPicture))
        assertEquals(listOf(OPEN_BUTTON) to listOf(PICTURE), lists to pictures)
    }

    @Test
    fun shouldGiveNoPictureOnceTheDeviceIsLocked() = runTest {
        val device = deviceInSession()
        device.camera.answer = {
            delay(100)
            PICTURE
        }

        val pictures = device.takePicture()
        runCurrent()
        device.presence.isAway = false
        advanceUntilIdle()

        assertEquals(listOf(ScreenPicture(CaptureFailure.CLOSED, null)), pictures)
    }

    @Test
    fun shouldTellThatThereIsNoPictureBeforeDartStopsWaiting() = runTest {
        val device = deviceInSession()
        device.camera.answer = { awaitCancellation() }

        val pictures = device.takePicture()
        advanceTimeBy(5_000)

        assertEquals(listOf(ScreenPicture(CaptureFailure.FAILED, null)), pictures)
    }

    @Test
    fun shouldWatchTheScreenOnlyWhileAPictureWithoutAListIsTaken() = runTest {
        val device = FakeDevice(this)

        val _ = device.takePicture()
        val duringPicture = device.eyes.isWatching
        runCurrent()

        assertEquals(true, duringPicture)
        device.assertNothingLeft()
    }

    @Test
    fun shouldNotTapAPointThatTheUserTouchedBetweenTheLookAndTheFirstAction() = runTest {
        val device = FakeDevice(this)
        look(device)
        val isWatchingTouches = device.display.isWatchingTouches

        device.control.userTouched()
        val answers = device.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(true, isWatchingTouches)
        assertEquals(
            listOf(
                ControlOutcome.Refused(
                    AndroidControlError.STALE,
                    "The screen has changed since the last picture. Look at it again for a new one.",
                    OPEN_BUTTON
                )
            ),
            answers
        )
        assertEquals(emptyList<String>(), device.hands.done)
    }

    @Test
    fun shouldNotTapAPointFromAPictureOfTheAppBefore() = runTest {
        val device = FakeDevice(this)
        look(device)
        device.show(button("Open"), packageName = MAPS_APP.packageName)
        val _ = device.describe()
        runCurrent()

        val answers = device.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(
            listOf(AndroidControlError.STALE),
            answers.map { (it as ControlOutcome.Refused).error }
        )
        assertEquals(emptyList<String>(), device.hands.done)
    }

    @Test
    fun shouldNotTapAPointFromAPictureOfAnAppThatCameUpInBetween() = runTest {
        val device = FakeDevice(this)
        val _ = device.perform(HOME_KEY)
        advanceUntilIdle()
        device.show(button("Open"), packageName = MAPS_APP.packageName)
        look(device)
        device.show(button("Open"))

        val answers = device.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(
            listOf(AndroidControlError.STALE),
            answers.map { (it as ControlOutcome.Refused).error }
        )
        assertEquals(listOf("press HOME"), device.hands.done)
    }

    @Test
    fun shouldTapAPointOfAPictureThatWasTakenAfterATouch() = runTest {
        val device = deviceInSession()
        device.control.userTouched()
        device.control.resume()
        look(device)

        val answers = device.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(listOf(ControlOutcome.Done(null, OPEN_BUTTON)), answers)
    }

    private val sheetAndKeyboard = listOf(
        ScreenWindow("io.jeph.apollo", fullScreen, layer = 3, root = null, WindowKind.APOLLO),
        ScreenWindow(null, fullScreen, layer = 4, root = null, WindowKind.KEYBOARD)
    )

    @Test
    fun shouldTapAPointOfTheFirstPictureWhichIsTakenUnderTheSheet() = runTest {
        val device = FakeDevice(this)
        val app = window(button("Open"))
        device.eyes.windows = sheetAndKeyboard + app
        device.eyes.isUnderSheet = true
        look(device)
        device.eyes.windows = listOf(app)
        device.eyes.isUnderSheet = false

        val answers = device.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(listOf(ControlOutcome.Done(null, OPEN_BUTTON)), answers)
        assertEquals(listOf("TAP at 536,1072"), device.hands.done)
    }

    @Test
    fun shouldNotTapAPointWhenAnotherAppIsUnderTheSheetThanInTheFirstPicture() = runTest {
        val device = FakeDevice(this)
        device.eyes.windows = sheetAndKeyboard + window(button("Open"))
        device.eyes.isUnderSheet = true
        look(device)
        device.show(button("Open"), packageName = MAPS_APP.packageName)
        device.eyes.isUnderSheet = false

        val answers = device.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(
            listOf(AndroidControlError.STALE),
            answers.map { (it as ControlOutcome.Refused).error }
        )
        assertEquals(emptyList<String>(), device.hands.done)
    }

    @Test
    fun shouldStopWatchingWhenNoActionFollowsALook() = runTest {
        val device = deviceAfterListing()

        advanceTimeBy(ControlTiming.LOOK_LASTS_MS)
        val isWatchingUntilThen = device.display.isWatchingTouches
        runCurrent()
        device.assertNothingLeft()
        val answers = device.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(true, isWatchingUntilThen)
        assertEquals(
            listOf(ControlOutcome.Refused(AndroidControlError.STALE, SCREEN_CHANGED, OPEN_BUTTON)),
            answers
        )
    }

    @Test
    fun shouldNotTapAPointOfAPictureThatFailed() = runTest {
        val device = FakeDevice(this)
        look(device)
        device.camera.answer = { ScreenPicture(CaptureFailure.BLOCKED, "Mail") }
        look(device)

        val answers = device.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(
            listOf(AndroidControlError.STALE),
            answers.map { (it as ControlOutcome.Refused).error }
        )
        assertEquals(emptyList<String>(), device.hands.done)
    }

    @Test
    fun shouldNotTapAPointWhosePictureFailsBeforeTheListIsThere() = runTest {
        val device = FakeDevice(this)
        device.eyes.onLook = { delay(100) }
        device.camera.answer = { ScreenPicture(CaptureFailure.FAILED, null) }
        look(device)
        advanceTimeBy(101)

        val answers = device.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(
            listOf(AndroidControlError.STALE),
            answers.map { (it as ControlOutcome.Refused).error }
        )
        assertEquals(emptyList<String>(), device.hands.done)
    }
}
