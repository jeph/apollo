package io.jeph.apollo.control

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

private val TAP_PLACE =
    PhoneAction.Tap(TapTarget.Point(PicturePoint(350, 700)), TapGesture.TAP)

@OptIn(ExperimentalCoroutinesApi::class)
class ControlPictureTest {
    private fun TestScope.look(phone: FakePhone) {
        val _ = phone.look()
        runCurrent()
        phone.control.takingPicture(false)
    }

    private fun TestScope.phoneInSession(): FakePhone {
        val phone = phoneAfterListing(MAIL_APP)
        val _ = phone.perform(HOME_KEY)
        advanceUntilIdle()
        return phone
    }

    @Test
    fun shouldHideThePillExactlyAsLongAsAPictureTakes() = runTest {
        val phone = phoneInSession()

        val answers = phone.describe()
        val whenAsked = phone.display.shown
        phone.control.takingPicture(true)
        advanceTimeBy(3_000)
        val duringPicture = phone.display.shown
        phone.control.takingPicture(false)

        assertEquals(null to null, whenAsked to duringPicture)
        assertEquals("Going to the home screen", phone.display.shown)
        assertEquals(listOf(OPEN_BUTTON), answers)
    }

    @Test
    fun shouldHideThePillFromAPictureWithoutAList() = runTest {
        val phone = phoneInSession()

        phone.control.takingPicture(true)

        assertEquals(null, phone.display.shown)
    }

    @Test
    fun shouldBringThePillBackSoonWhenNoPictureFollowsTheList() = runTest {
        val phone = phoneInSession()

        val _ = phone.describe()
        advanceTimeBy(ControlTiming.PICTURE_STARTS_MS + 1)

        assertEquals("Going to the home screen", phone.display.shown)
    }

    @Test
    fun shouldPauseForATouchDuringAPictureWithoutShowingItInThePicture() = runTest {
        val phone = phoneInSession()
        val _ = phone.describe()
        phone.control.takingPicture(true)
        runCurrent()

        val isWatchingTouches = phone.display.isWatchingTouches
        phone.control.userTouched()
        val duringPicture = phone.display.shown
        phone.control.takingPicture(false)
        val answers = phone.perform(HOME_KEY)
        runCurrent()

        assertEquals(true to null, isWatchingTouches to duringPicture)
        assertEquals("Paused", phone.display.shown)
        assertEquals(emptyList<PhoneOutcome>(), answers)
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
        val phone = FakePhone(this, listOf(MAIL_APP, MAPS_APP))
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
        val phone = FakePhone(this, listOf(MAIL_APP, MAPS_APP))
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
        val phone = FakePhone(this, listOf(MAIL_APP, MAPS_APP))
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
        val phone = phoneAfterListing(MAIL_APP)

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
    fun shouldNotTapAPointThatShowsAnotherAppAfterAQuestion() = runTest {
        val phone = FakePhone(this, emptyList())
        look(phone)

        val answers = phone.perform(TAP_PLACE)
        runCurrent()
        phone.show(button("Open"), packageName = MAPS_APP.packageName)
        phone.display.answer(Answer.ALLOW)
        advanceUntilIdle()

        assertEquals(
            listOf(PhoneError.STALE),
            answers.map { (it as PhoneOutcome.Refused).error }
        )
        assertEquals(emptyList<String>(), phone.hands.done)
    }
}
