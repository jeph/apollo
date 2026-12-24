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
class PastApolloPictureTest {
    private fun TestScope.phoneInSession(): FakePhone {
        val phone = phoneAfterListing()
        phone.camera.seesPastApollo = true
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
    fun shouldTapAPointOfThePicture() = runTest {
        val phone = phoneInSession()
        val _ = phone.describe()
        val _ = phone.takePicture()
        runCurrent()

        val answers = phone.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(listOf(PhoneOutcome.Done(null, OPEN_BUTTON)), answers)
    }

    @Test
    fun shouldNotTapAPointWhenTheAppHidesItsScreen() = runTest {
        val phone = phoneInSession()
        val blocked = ScreenPicture(CaptureFailure.BLOCKED, "Mail")
        phone.camera.answer = { blocked }
        val _ = phone.describe()
        val pictures = phone.takePicture()
        runCurrent()

        val answers = phone.perform(TAP_PLACE)
        advanceUntilIdle()

        assertEquals(listOf(blocked), pictures)
        assertEquals(
            listOf(PhoneError.STALE),
            answers.map { (it as PhoneOutcome.Refused).error }
        )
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
    fun shouldGiveUpInTimeForAnotherWayOfTakingThePicture() = runTest {
        val phone = phoneInSession()
        phone.camera.answer = { awaitCancellation() }

        val pictures = phone.takePicture()
        advanceTimeBy(ControlTiming.PICTURE_TAKES_MS + 1)

        assertEquals(listOf<ScreenPicture?>(null), pictures)
    }

    @Test
    fun shouldHideThePillFromAPictureThatIsTakenInAnotherWay() = runTest {
        val phone = phoneInSession()
        phone.camera.answer = { null }
        val _ = phone.describe()
        val _ = phone.takePicture()
        runCurrent()

        phone.control.onPicture(PictureStep.STARTED)
        val duringPicture = phone.display.shown
        phone.control.onPicture(PictureStep.TAKEN)

        assertEquals(null to STEP, duringPicture to phone.display.shown)
    }

    @Test
    fun shouldWatchTheScreenOnlyWhileAPictureWithoutAListIsTaken() = runTest {
        val phone = FakePhone(this)
        phone.camera.seesPastApollo = true

        val _ = phone.takePicture()
        val duringPicture = phone.eyes.isWatching
        runCurrent()

        assertEquals(true, duringPicture)
        phone.assertNothingLeft()
    }
}
