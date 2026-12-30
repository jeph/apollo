package io.jeph.apollo.control

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class AndroidControlTest {
    private fun refused(error: AndroidControlError) = listOf(ControlOutcome.Refused(error))

    private fun TestScope.pausedDevice(): FakeDevice {
        val device = deviceAfterListing()
        val _ = device.perform(HOME_KEY)
        advanceUntilIdle()
        device.control.userTouched()
        return device
    }

    @Test
    fun shouldTapAndTellWhatTheScreenShowsAfterwards() = runTest {
        val device = deviceAfterListing()

        val answers = device.perform(TAP_OPEN)
        advanceTimeBy(MarkTiming.LEAD_MS + 1)
        device.show(button("Archive"))
        advanceUntilIdle()

        assertEquals(listOf("click Open"), device.hands.done)
        assertEquals(
            listOf(
                ControlOutcome.Done("Open", ScreenDescription("Mail", "[2] button \"Archive\""))
            ),
            answers
        )
        assertEquals("Tapping “Open”", device.display.shown)
    }

    @Test
    fun shouldTapWhatBuysOrSendsOrDeletesAtOnce() = runTest {
        for (label in listOf("Buy now", "Send", "Delete")) {
            val device = FakeDevice(this)
            device.show(button(label))
            val _ = device.describe()
            runCurrent()

            val answers = device.perform(TAP_OPEN)
            advanceUntilIdle()

            val screen = ScreenDescription("Mail", "[1] button \"$label\"")
            assertEquals(listOf("click $label"), device.hands.done)
            assertEquals(listOf(ControlOutcome.Done(label, screen)), answers)
        }
    }

    @Test
    fun shouldNotActWhenTheScreenChangedDuringAPause() = runTest {
        val device = pausedDevice()

        val answers = device.perform(TAP_OPEN)
        runCurrent()
        device.show(button("Delete"))
        device.control.resume()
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
        assertEquals(listOf("press HOME"), device.hands.done)
    }

    private fun focusedField(name: String) = text("", key = name).copy(
        className = "android.widget.EditText",
        hint = name,
        isEditable = true,
        isFocused = true
    )

    @Test
    fun shouldNotTypeIntoAnotherFieldThanBeforeAPause() = runTest {
        val device = FakeDevice(this)
        device.show(focusedField("Subject"))
        val _ = device.describe()
        runCurrent()
        device.eyes.onLook = { device.control.userTouched() }

        val answers =
            device.perform(AndroidAction.TypeText("Hi", null, replace = false, submit = false))
        runCurrent()
        val shown = device.display.shown
        device.eyes.onLook = {}
        device.show(focusedField("Message"))
        device.control.resume()
        advanceUntilIdle()

        assertEquals("Paused", shown)
        assertEquals(
            listOf(
                ControlOutcome.Refused(
                    AndroidControlError.STALE,
                    "The screen changed before this could be done. Use the new list.",
                    ScreenDescription("Mail", "[2] text field \"Message\" focused")
                )
            ),
            answers
        )
        assertEquals(emptyList<String>(), device.hands.done)
    }

    @Test
    fun shouldAnswerOnceAndDoNothingWhenEndedWhilePaused() = runTest {
        val endings = listOf<Pair<AndroidControlError, (FakeDevice) -> Unit>>(
            AndroidControlError.STOPPED to { it.control.finish(AndroidControlError.STOPPED) },
            AndroidControlError.CLOSED to { it.control.end() },
            AndroidControlError.OFF to { it.control.end(AndroidControlError.OFF) }
        )

        for ((error, end) in endings) {
            val device = deviceAfterListing()
            val _ = device.perform(HOME_KEY)
            advanceUntilIdle()
            device.control.userTouched()
            val answers = device.perform(HOME_KEY)
            runCurrent()
            end(device)
            device.control.resume()
            advanceUntilIdle()

            assertEquals(refused(error), answers)
            assertEquals(listOf("press HOME"), device.hands.done)
            device.assertNothingLeft()
        }
    }

    @Test
    fun shouldTellThatAnActionWasCutShortWhenEndedInTheMiddleOfIt() = runTest {
        val endings = listOf<(FakeDevice) -> Unit>(
            { it.control.finish(AndroidControlError.STOPPED) },
            { it.control.end() },
            { it.control.end(AndroidControlError.OFF) }
        )

        for (end in endings) {
            val device = deviceAfterListing()
            val acting = CompletableDeferred<Attempt>()
            device.hands.answer = { acting.await() }
            val answers = device.perform(TAP_OPEN)
            advanceTimeBy(MarkTiming.LEAD_MS + 1)
            end(device)
            acting.complete(Attempt.Done)
            advanceUntilIdle()

            assertEquals(refused(AndroidControlError.INTERRUPTED), answers)
            device.assertNothingLeft()
        }
    }

    @Test
    fun shouldTellThatAnActionWasCutShortWhenTheDeviceLocksWhileTheScreenSettles() = runTest {
        val device = deviceAfterListing()

        val answers = device.perform(TAP_OPEN)
        advanceTimeBy(MarkTiming.LEAD_MS + 1)
        device.presence.isAway = false
        advanceUntilIdle()

        assertEquals(refused(AndroidControlError.INTERRUPTED), answers)
    }

    @Test
    fun shouldNotActOnceTheDeviceIsLockedDuringAPause() = runTest {
        val device = pausedDevice()

        val answers = device.perform(TAP_OPEN)
        runCurrent()
        device.presence.isAway = false
        device.control.resume()
        advanceUntilIdle()

        assertEquals(refused(AndroidControlError.CLOSED), answers)
        assertEquals(listOf("press HOME"), device.hands.done)
        device.assertNothingLeft()
    }

    @Test
    fun shouldKeepATaskEndedThatTheUserEndedAndLetTheNextOneStart() = runTest {
        val endings = listOf<Pair<AndroidControlError, (FakeDevice) -> Unit>>(
            AndroidControlError.STOPPED to { it.control.finish(AndroidControlError.STOPPED) },
            AndroidControlError.CLOSED to { it.control.finish(AndroidControlError.CLOSED) },
            AndroidControlError.CLOSED to {
                it.presence.isAway = false
                val _ = it.perform(HOME_KEY)
                it.presence.isAway = true
            }
        )

        for ((error, end) in endings) {
            val device = deviceAfterListing()
            val _ = device.perform(HOME_KEY)
            advanceUntilIdle()
            end(device)

            val ended = device.perform(HOME_KEY)
            val unread = device.describe()
            val next = device.perform(HOME_KEY, NEXT_TASK)
            advanceUntilIdle()

            assertEquals(refused(error), ended)
            assertEquals(listOf<ScreenDescription?>(null), unread)
            assertEquals(listOf(ControlOutcome.Done(null, OPEN_BUTTON)), next)
        }
    }

    @Test
    fun shouldKeepATaskEndedThatHadOnlyLooked() = runTest {
        val endings = listOf<(FakeDevice) -> Unit>(
            { it.control.finish(AndroidControlError.CLOSED) },
            {
                advanceTimeBy(ControlTiming.LOOK_LASTS_MS + 1)
                it.control.finish(AndroidControlError.CLOSED)
            },
            {
                it.presence.isAway = false
                val _ = it.describe()
                it.presence.isAway = true
            }
        )

        for (end in endings) {
            val device = deviceAfterListing()
            end(device)

            val ended = device.perform(HOME_KEY)
            val next = device.perform(HOME_KEY, NEXT_TASK)
            advanceUntilIdle()

            assertEquals(refused(AndroidControlError.CLOSED), ended)
            assertEquals(listOf(ControlOutcome.Done(null, OPEN_BUTTON)), next)
        }
    }

    @Test
    fun shouldCloseWhatAnEarlierTaskWaitsForWhenAnotherTaskStarts() = runTest {
        val device = pausedDevice()

        val earlier = device.perform(TAP_OPEN)
        runCurrent()
        val next = device.perform(HOME_KEY, NEXT_TASK)
        advanceUntilIdle()

        assertEquals(refused(AndroidControlError.CLOSED), earlier)
        assertEquals(listOf(ControlOutcome.Done(null, OPEN_BUTTON)), next)
        assertEquals(listOf("press HOME", "press HOME"), device.hands.done)
    }

    @Test
    fun shouldNotLetNumbersFromAnotherTaskReachTheScreen() = runTest {
        val device = deviceAfterListing()
        val _ = device.perform(HOME_KEY)
        advanceUntilIdle()

        val answers = device.perform(TAP_OPEN, NEXT_TASK)
        advanceUntilIdle()

        assertEquals(
            listOf(ControlOutcome.Refused(AndroidControlError.STALE, SCREEN_CHANGED, OPEN_BUTTON)),
            answers
        )
    }

    @Test
    fun shouldPerformActionsOneAfterTheOther() = runTest {
        val device = deviceAfterListing()
        val acting = CompletableDeferred<Attempt>()
        device.hands.answer = { acting.await() }

        val first = device.perform(TAP_OPEN)
        val second = device.perform(HOME_KEY)
        advanceTimeBy(MarkTiming.LEAD_MS + 1)
        val doneMeanwhile = device.hands.done.toList()
        acting.complete(Attempt.Done)
        advanceUntilIdle()

        assertEquals(listOf("click Open"), doneMeanwhile)
        assertEquals(listOf("click Open", "press HOME"), device.hands.done)
        assertEquals(1 to 1, first.size to second.size)
    }

    @Test
    fun shouldGiveUpWhenTheUserDoesNotResume() = runTest {
        val device = pausedDevice()

        val answers = device.perform(TAP_OPEN)
        advanceTimeBy(ControlTiming.WAITING_MS)
        val early = answers.toList()
        runCurrent()

        assertEquals(emptyList<ControlOutcome>(), early)
        assertEquals(refused(AndroidControlError.EXPIRED), answers)
        assertEquals(listOf("press HOME"), device.hands.done)
    }

    @Test
    fun shouldCountTwoPausesAsOneWait() = runTest {
        val device = pausedDevice()

        val answers = device.perform(HOME_KEY)
        advanceTimeBy(ControlTiming.WAITING_MS / 2)
        device.eyes.onLook = { device.control.userTouched() }
        device.control.resume()
        advanceTimeBy(ControlTiming.WAITING_MS / 2)
        val early = answers.toList()
        runCurrent()

        assertEquals(emptyList<ControlOutcome>(), early)
        assertEquals(refused(AndroidControlError.EXPIRED), answers)
        assertEquals(listOf("press HOME"), device.hands.done)
    }

    @Test
    fun shouldWaitAfterTheUserTouchedTheScreenUntilTheyResume() = runTest {
        val device = deviceAfterListing()
        val _ = device.perform(HOME_KEY)
        advanceUntilIdle()

        device.control.userTouched()
        val answers = device.perform(AndroidAction.PressKey(AndroidKey.BACK))
        runCurrent()
        val shown = device.display.shown
        val doneMeanwhile = device.hands.done.toList()
        device.control.resume()
        advanceUntilIdle()

        assertEquals("Paused", shown)
        assertEquals(listOf("press HOME"), doneMeanwhile)
        assertEquals(listOf("press HOME", "press BACK"), device.hands.done)
        assertEquals(listOf(ControlOutcome.Done(null, OPEN_BUTTON)), answers)
    }

    @Test
    fun shouldPauseWhenTheUserTouchedTheScreenDuringAGesture() = runTest {
        val device = deviceAfterListing()
        device.hands.answer = { Attempt.Disturbed }

        val answers = device.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(
            listOf(
                ControlOutcome.Refused(
                    AndroidControlError.INTERRUPTED,
                    "The user touched the screen meanwhile. Look before doing it again.",
                    OPEN_BUTTON
                )
            ),
            answers
        )
        assertEquals("Paused", device.display.shown)
    }

    @Test
    fun shouldTellWhenAnAppNeverAnswersAnAction() = runTest {
        val device = deviceAfterListing()
        device.hands.neverAnswer()

        val answers = device.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(
            listOf(
                ControlOutcome.Refused(
                    AndroidControlError.INTERRUPTED,
                    "The app took too long to answer. Look before doing it again.",
                    OPEN_BUTTON
                )
            ),
            answers
        )
    }

    @Test
    fun shouldTellWhenAnAppRefusesAnAction() = runTest {
        val device = deviceAfterListing()
        device.hands.answer = { Attempt.Refused("No.") }

        val answers = device.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(
            listOf(ControlOutcome.Refused(AndroidControlError.FAILED, "No.", OPEN_BUTTON)),
            answers
        )
    }

    @Test
    fun shouldTellWhenAnOpenedAppStaysAway() = runTest {
        val device = deviceAfterListing()

        val answers = device.perform(AndroidAction.OpenApp("Maps"))
        advanceUntilIdle()

        assertEquals(listOf("launch com.maps"), device.hands.done)
        assertEquals(
            listOf(
                ControlOutcome.Refused(
                    AndroidControlError.FAILED,
                    "The app didn't come to the front.",
                    OPEN_BUTTON
                )
            ),
            answers
        )
    }

    @Test
    fun shouldNotActBehindASheetThatStaysOpen() = runTest {
        val device = deviceAfterListing()
        device.presence.closesSheet = false

        val answers = device.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(
            listOf(
                ControlOutcome.Refused(
                    AndroidControlError.FAILED,
                    "Apollo's own window didn't close."
                )
            ),
            answers
        )
        assertEquals(emptyList<String>(), device.hands.done)
    }

    @Test
    fun shouldNotActOnASheetThatWasOpenedAgainDuringAPause() = runTest {
        val device = pausedDevice()

        val answers = device.perform(HOME_KEY)
        runCurrent()
        device.presence.closesSheet = false
        device.control.resume()
        advanceUntilIdle()

        assertEquals(
            listOf(
                ControlOutcome.Refused(
                    AndroidControlError.FAILED,
                    "Apollo's own window didn't close."
                )
            ),
            answers
        )
        assertEquals(listOf("press HOME"), device.hands.done)
    }

    @Test
    fun shouldNameTheButtonThatAGestureInTheMiddleOfAListTouches() = runTest {
        val middle = ScreenArea(0, 1150, 1080, 1250)
        val list =
            list(button("Account", bounds = row(1)), button("Delete account", bounds = middle))

        for (gesture in listOf(TapGesture.TAP, TapGesture.DOUBLE_TAP, TapGesture.LONG_PRESS)) {
            val device = FakeDevice(this)
            device.show(list)
            val _ = device.describe()
            runCurrent()

            val answers = device.perform(AndroidAction.Tap(TapTarget.Element(1), gesture))
            advanceUntilIdle()

            assertEquals(listOf("$gesture at 540,1200"), device.hands.done)
            assertEquals(
                listOf("Delete account"),
                answers.map { (it as ControlOutcome.Done).target }
            )
        }
    }

    @Test
    fun shouldLeaveTheChoiceOfAnAppForALinkToTheUser() = runTest {
        val device = deviceAfterListing()
        device.apps.linkHandler = LinkHandler.Chooser
        val link = AndroidAction.OpenLink("https://example.com/a")

        val opened = device.perform(link)
        runCurrent()
        device.show(button("Maps"), packageName = "android")
        advanceUntilIdle()
        val tapped = device.perform(AndroidAction.PressKey(AndroidKey.BACK))
        advanceUntilIdle()

        assertEquals(listOf("launch https://example.com/a"), device.hands.done)
        assertEquals(
            listOf(
                ControlOutcome.Done(
                    "example.com",
                    ScreenDescription(
                        "android",
                        "Android is asking the user which app opens this link. " +
                            "Only the user can choose there. " +
                            "Tell them, and look again once they have."
                    )
                )
            ),
            opened
        )
        assertEquals(
            listOf(AndroidControlError.FORBIDDEN),
            tapped.map { (it as ControlOutcome.Refused).error }
        )
    }

    private val hiddenMail = ScreenDescription(
        "Mail",
        "This app hides its screen from pictures, so Apollo doesn't read it or do anything " +
            "in it. Going back, going home and opening another app still work."
    )

    @Test
    fun shouldNeverDescribeAnAppThatHidesItsScreen() = runTest {
        val device = FakeDevice(this)
        device.eyes.hidingApps = setOf(MAIL_APP.packageName)

        val descriptions = List(2) { device.describe().also { runCurrent() } }

        assertEquals(List(2) { listOf(hiddenMail) }, descriptions)
    }

    @Test
    fun shouldDoNothingInAnAppThatHidesItsScreen() = runTest {
        val place = PicturePoint(350, 700)
        val actions = listOf(
            TAP_OPEN,
            AndroidAction.Tap(TapTarget.Point(place), TapGesture.TAP),
            AndroidAction.Swipe(place, PicturePoint(350, 100), hold = false),
            AndroidAction.TypeText("Hi", null, replace = false, submit = true),
            AndroidAction.Scroll(ScrollDirection.DOWN, element = null),
            AndroidAction.PressKey(AndroidKey.ENTER)
        )

        for (action in actions) {
            val device = FakeDevice(this)
            device.show(button("Open"), focusedField("Message"))
            val _ = device.look()
            runCurrent()
            device.eyes.hidingApps = setOf(MAIL_APP.packageName)

            val answers = device.perform(action)
            advanceUntilIdle()

            assertEquals(
                listOf(ControlOutcome.Refused(AndroidControlError.FORBIDDEN, hiddenMail.elements)),
                answers
            )
            assertEquals(emptyList<String>(), device.hands.done)
        }
    }

    @Test
    fun shouldLeaveAnAppThatHidesItsScreen() = runTest {
        val device = FakeDevice(this)
        device.eyes.hidingApps = setOf(MAIL_APP.packageName)

        val back = device.perform(AndroidAction.PressKey(AndroidKey.BACK))
        val home = device.perform(HOME_KEY)
        advanceUntilIdle()
        val opened = device.perform(AndroidAction.OpenApp("Maps"))
        runCurrent()
        device.show(button("Open"), packageName = MAPS_APP.packageName)
        advanceUntilIdle()

        assertEquals(listOf("press BACK", "press HOME", "launch com.maps"), device.hands.done)
        assertEquals(
            listOf(
                ControlOutcome.Done(null, hiddenMail),
                ControlOutcome.Done(null, hiddenMail),
                ControlOutcome.Done("Maps", ScreenDescription("Maps", "[1] button \"Open\""))
            ),
            back + home + opened
        )
    }

    @Test
    fun shouldForgetTheNumbersAndPicturesOfAnAppOnceItHidesItsScreen() = runTest {
        val device = FakeDevice(this)
        val _ = device.look()
        runCurrent()
        device.eyes.hidingApps = setOf(MAIL_APP.packageName)
        val _ = device.describe()
        runCurrent()
        device.eyes.hidingApps = emptySet()

        val tapped = device.perform(TAP_OPEN)
        advanceUntilIdle()
        val touched = device.perform(
            AndroidAction.Tap(TapTarget.Point(PicturePoint(350, 700)), TapGesture.TAP)
        )
        advanceUntilIdle()

        assertEquals(
            List(2) { AndroidControlError.STALE },
            (tapped + touched).map { (it as ControlOutcome.Refused).error }
        )
        assertEquals(emptyList<String>(), device.hands.done)
    }

    @Test
    fun shouldDescribeNothingWhileTheUserIsInApollo() = runTest {
        val device = FakeDevice(this)
        device.presence.isAway = false

        val answers = device.describe()

        assertEquals(listOf<ScreenDescription?>(null), answers)
        device.assertNothingLeft()
    }
}
