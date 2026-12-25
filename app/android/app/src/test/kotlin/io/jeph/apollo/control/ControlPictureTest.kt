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

private const val STEP = "Going to the home screen"
private val TAP_PLACE =
    PhoneAction.Tap(TapTarget.Point(PicturePoint(350, 700)), TapGesture.TAP)

@OptIn(ExperimentalCoroutinesApi::class)
class ControlPictureTest {
    private fun TestScope.look(phone: FakePhone) {
        val _ = phone.look()
        runCurrent()
    }

    private fun TestScope.phoneInSession(): FakePhone {
        val phone = phoneAfterListing()
        val _ = phone.perform(HOME_KEY)
        advanceUntilIdle()
        return phone
    }

    @Test
    fun shouldKeepThePillThroughoutALook() = runTest {
        val phone = phoneInSession()
        phone.camera.answer = {
            delay(400)
            PICTURE
        }

        val lists = phone.describe()
        val pictures = phone.takePicture()
        val whenAsked = phone.display.shown
        advanceTimeBy(200)
        val duringPicture = phone.display.shown
        advanceUntilIdle()

        assertEquals(listOf(STEP, STEP), listOf(whenAsked, duringPicture))
        assertEquals(listOf(OPEN_BUTTON) to listOf(PICTURE), lists to pictures)
    }

    @Test
    fun shouldGiveNoPictureOnceThePhoneIsLocked() = runTest {
        val phone = phoneInSession()
        phone.camera.answer = {
            delay(100)
            PICTURE
        }

        val pictures = phone.takePicture()
        runCurrent()
        phone.presence.isAway = false
        advanceUntilIdle()

        assertEquals(listOf(ScreenPicture(CaptureFailure.CLOSED, null)), pictures)
    }

    @Test
    fun shouldTellThatThereIsNoPictureBeforeDartStopsWaiting() = runTest {
        val phone = phoneInSession()
        phone.camera.answer = { awaitCancellation() }

        val pictures = phone.takePicture()
        advanceTimeBy(5_000)

        assertEquals(listOf(ScreenPicture(CaptureFailure.FAILED, null)), pictures)
    }

    @Test
    fun shouldWatchTheScreenOnlyWhileAPictureWithoutAListIsTaken() = runTest {
        val phone = FakePhone(this)

        val _ = phone.takePicture()
        val duringPicture = phone.eyes.isWatching
        runCurrent()

        assertEquals(true, duringPicture)
        phone.assertNothingLeft()
    }

    @Test
    fun shouldNotTapAPointThatTheUserTouchedBetweenTheLookAndTheFirstAction() = runTest {
        val phone = FakePhone(this)
        look(phone)
        val isWatchingTouches = phone.display.isWatchingTouches

        phone.control.userTouched()
        val answers = phone.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(true, isWatchingTouches)
        assertEquals(
            listOf(
                PhoneOutcome.Refused(
                    PhoneError.STALE,
                    "The screen has changed since the last picture. Look at it again for a new one.",
                    OPEN_BUTTON
                )
            ),
            answers
        )
        assertEquals(emptyList<String>(), phone.hands.done)
    }

    @Test
    fun shouldNotTapAPointFromAPictureOfTheAppBefore() = runTest {
        val phone = FakePhone(this)
        look(phone)
        phone.show(button("Open"), packageName = MAPS_APP.packageName)
        val _ = phone.describe()
        runCurrent()

        val answers = phone.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(
            listOf(PhoneError.STALE),
            answers.map { (it as PhoneOutcome.Refused).error }
        )
        assertEquals(emptyList<String>(), phone.hands.done)
    }

    @Test
    fun shouldNotTapAPointFromAPictureOfAnAppThatCameUpInBetween() = runTest {
        val phone = FakePhone(this)
        val _ = phone.perform(HOME_KEY)
        advanceUntilIdle()
        phone.show(button("Open"), packageName = MAPS_APP.packageName)
        look(phone)
        phone.show(button("Open"))

        val answers = phone.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(
            listOf(PhoneError.STALE),
            answers.map { (it as PhoneOutcome.Refused).error }
        )
        assertEquals(listOf("press HOME"), phone.hands.done)
    }

    @Test
    fun shouldTapAPointOfAPictureThatWasTakenAfterATouch() = runTest {
        val phone = phoneInSession()
        phone.control.userTouched()
        phone.control.resume()
        look(phone)

        val answers = phone.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(listOf(PhoneOutcome.Done(null, OPEN_BUTTON)), answers)
    }

    private val sheetAndKeyboard = listOf(
        ScreenWindow("io.jeph.apollo", phone, layer = 3, root = null, WindowKind.APOLLO),
        ScreenWindow(null, phone, layer = 4, root = null, WindowKind.KEYBOARD)
    )

    @Test
    fun shouldTapAPointOfTheFirstPictureWhichIsTakenUnderTheSheet() = runTest {
        val phone = FakePhone(this)
        val app = window(button("Open"))
        phone.eyes.windows = sheetAndKeyboard + app
        phone.eyes.isUnderSheet = true
        look(phone)
        phone.eyes.windows = listOf(app)
        phone.eyes.isUnderSheet = false

        val answers = phone.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(listOf(PhoneOutcome.Done(null, OPEN_BUTTON)), answers)
        assertEquals(listOf("TAP at 536,1072"), phone.hands.done)
    }

    @Test
    fun shouldNotTapAPointWhenAnotherAppIsUnderTheSheetThanInTheFirstPicture() = runTest {
        val phone = FakePhone(this)
        phone.eyes.windows = sheetAndKeyboard + window(button("Open"))
        phone.eyes.isUnderSheet = true
        look(phone)
        phone.show(button("Open"), packageName = MAPS_APP.packageName)
        phone.eyes.isUnderSheet = false

        val answers = phone.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(
            listOf(PhoneError.STALE),
            answers.map { (it as PhoneOutcome.Refused).error }
        )
        assertEquals(emptyList<String>(), phone.hands.done)
    }

    @Test
    fun shouldStopWatchingWhenNoActionFollowsALook() = runTest {
        val phone = phoneAfterListing()

        advanceTimeBy(ControlTiming.LOOK_LASTS_MS)
        val isWatchingUntilThen = phone.display.isWatchingTouches
        runCurrent()
        phone.assertNothingLeft()
        val answers = phone.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(true, isWatchingUntilThen)
        assertEquals(
            listOf(PhoneOutcome.Refused(PhoneError.STALE, SCREEN_CHANGED, OPEN_BUTTON)),
            answers
        )
    }

    @Test
    fun shouldNotTapAPointOfAPictureThatFailed() = runTest {
        val phone = FakePhone(this)
        look(phone)
        phone.camera.answer = { ScreenPicture(CaptureFailure.BLOCKED, "Mail") }
        look(phone)

        val answers = phone.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(
            listOf(PhoneError.STALE),
            answers.map { (it as PhoneOutcome.Refused).error }
        )
        assertEquals(emptyList<String>(), phone.hands.done)
    }

    @Test
    fun shouldNotTapAPointWhosePictureFailsBeforeTheListIsThere() = runTest {
        val phone = FakePhone(this)
        phone.eyes.onLook = { delay(100) }
        phone.camera.answer = { ScreenPicture(CaptureFailure.FAILED, null) }
        look(phone)
        advanceTimeBy(101)

        val answers = phone.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(
            listOf(PhoneError.STALE),
            answers.map { (it as PhoneOutcome.Refused).error }
        )
        assertEquals(emptyList<String>(), phone.hands.done)
    }
}
