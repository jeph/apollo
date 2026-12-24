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
class PhoneControlTest {
    private fun refused(error: PhoneError) = listOf(PhoneOutcome.Refused(error))

    private fun TestScope.pausedPhone(): FakePhone {
        val phone = phoneAfterListing()
        val _ = phone.perform(HOME_KEY)
        advanceUntilIdle()
        phone.control.userTouched()
        return phone
    }

    @Test
    fun shouldTapAndTellWhatTheScreenShowsAfterwards() = runTest {
        val phone = phoneAfterListing()

        val answers = phone.perform(TAP_OPEN)
        runCurrent()
        phone.show(button("Archive"))
        advanceUntilIdle()

        assertEquals(listOf("click Open"), phone.hands.done)
        assertEquals(
            listOf(PhoneOutcome.Done("Open", ScreenDescription("Mail", "[2] button \"Archive\""))),
            answers
        )
        assertEquals("Tapping “Open”", phone.display.shown)
    }

    @Test
    fun shouldTapWhatBuysOrSendsOrDeletesAtOnce() = runTest {
        for (label in listOf("Buy now", "Send", "Delete")) {
            val phone = FakePhone(this)
            phone.show(button(label))
            val _ = phone.describe()
            runCurrent()

            val answers = phone.perform(TAP_OPEN)
            advanceUntilIdle()

            val screen = ScreenDescription("Mail", "[1] button \"$label\"")
            assertEquals(listOf("click $label"), phone.hands.done)
            assertEquals(listOf(PhoneOutcome.Done(label, screen)), answers)
        }
    }

    @Test
    fun shouldNotActWhenTheScreenChangedDuringAPause() = runTest {
        val phone = pausedPhone()

        val answers = phone.perform(TAP_OPEN)
        runCurrent()
        phone.show(button("Delete"))
        phone.control.resume()
        advanceUntilIdle()

        assertEquals(
            listOf(
                PhoneOutcome.Refused(
                    PhoneError.STALE,
                    SCREEN_CHANGED,
                    ScreenDescription("Mail", "[2] button \"Delete\"")
                )
            ),
            answers
        )
        assertEquals(listOf("press HOME"), phone.hands.done)
    }

    private fun focusedField(name: String) = text("", key = name).copy(
        className = "android.widget.EditText",
        hint = name,
        isEditable = true,
        isFocused = true
    )

    @Test
    fun shouldNotTypeIntoAnotherFieldThanBeforeAPause() = runTest {
        val phone = FakePhone(this)
        phone.show(focusedField("Subject"))
        val _ = phone.describe()
        runCurrent()
        phone.eyes.onLook = { phone.control.userTouched() }

        val answers =
            phone.perform(PhoneAction.TypeText("Hi", null, replace = false, submit = false))
        runCurrent()
        val shown = phone.display.shown
        phone.eyes.onLook = {}
        phone.show(focusedField("Message"))
        phone.control.resume()
        advanceUntilIdle()

        assertEquals("Paused", shown)
        assertEquals(
            listOf(
                PhoneOutcome.Refused(
                    PhoneError.STALE,
                    "The screen changed before this could be done. Use the new list.",
                    ScreenDescription("Mail", "[2] text field \"Message\" focused")
                )
            ),
            answers
        )
        assertEquals(emptyList<String>(), phone.hands.done)
    }

    @Test
    fun shouldAnswerOnceAndDoNothingWhenEndedWhilePaused() = runTest {
        val endings = listOf<Pair<PhoneError, (FakePhone) -> Unit>>(
            PhoneError.STOPPED to { it.control.finish(PhoneError.STOPPED) },
            PhoneError.CLOSED to { it.control.end() },
            PhoneError.OFF to { it.control.end(PhoneError.OFF) }
        )

        for ((error, end) in endings) {
            val phone = phoneAfterListing()
            val _ = phone.perform(HOME_KEY)
            advanceUntilIdle()
            phone.control.userTouched()
            val answers = phone.perform(HOME_KEY)
            runCurrent()
            end(phone)
            phone.control.resume()
            advanceUntilIdle()

            assertEquals(refused(error), answers)
            assertEquals(listOf("press HOME"), phone.hands.done)
            phone.assertNothingLeft()
        }
    }

    @Test
    fun shouldTellThatAnActionWasCutShortWhenEndedInTheMiddleOfIt() = runTest {
        val endings = listOf<(FakePhone) -> Unit>(
            { it.control.finish(PhoneError.STOPPED) },
            { it.control.end() },
            { it.control.end(PhoneError.OFF) }
        )

        for (end in endings) {
            val phone = phoneAfterListing()
            val acting = CompletableDeferred<Attempt>()
            phone.hands.answer = { acting.await() }
            val answers = phone.perform(TAP_OPEN)
            runCurrent()
            end(phone)
            acting.complete(Attempt.Done)
            advanceUntilIdle()

            assertEquals(refused(PhoneError.INTERRUPTED), answers)
            phone.assertNothingLeft()
        }
    }

    @Test
    fun shouldTellThatAnActionWasCutShortWhenThePhoneLocksWhileTheScreenSettles() = runTest {
        val phone = phoneAfterListing()

        val answers = phone.perform(TAP_OPEN)
        runCurrent()
        phone.presence.isAway = false
        advanceUntilIdle()

        assertEquals(refused(PhoneError.INTERRUPTED), answers)
    }

    @Test
    fun shouldNotActOnceThePhoneIsLockedDuringAPause() = runTest {
        val phone = pausedPhone()

        val answers = phone.perform(TAP_OPEN)
        runCurrent()
        phone.presence.isAway = false
        phone.control.resume()
        advanceUntilIdle()

        assertEquals(refused(PhoneError.CLOSED), answers)
        assertEquals(listOf("press HOME"), phone.hands.done)
        phone.assertNothingLeft()
    }

    @Test
    fun shouldKeepATaskEndedThatTheUserEndedAndLetTheNextOneStart() = runTest {
        val endings = listOf<Pair<PhoneError, (FakePhone) -> Unit>>(
            PhoneError.STOPPED to { it.control.finish(PhoneError.STOPPED) },
            PhoneError.CLOSED to { it.control.finish(PhoneError.CLOSED) },
            PhoneError.CLOSED to {
                it.presence.isAway = false
                val _ = it.perform(HOME_KEY)
                it.presence.isAway = true
            }
        )

        for ((error, end) in endings) {
            val phone = phoneAfterListing()
            val _ = phone.perform(HOME_KEY)
            advanceUntilIdle()
            end(phone)

            val ended = phone.perform(HOME_KEY)
            val unread = phone.describe()
            val next = phone.perform(HOME_KEY, NEXT_TASK)
            advanceUntilIdle()

            assertEquals(refused(error), ended)
            assertEquals(listOf<ScreenDescription?>(null), unread)
            assertEquals(listOf(PhoneOutcome.Done(null, OPEN_BUTTON)), next)
        }
    }

    @Test
    fun shouldKeepATaskEndedThatHadOnlyLooked() = runTest {
        val endings = listOf<(FakePhone) -> Unit>(
            { it.control.finish(PhoneError.CLOSED) },
            {
                advanceTimeBy(ControlTiming.LOOK_LASTS_MS + 1)
                it.control.finish(PhoneError.CLOSED)
            },
            {
                it.presence.isAway = false
                val _ = it.describe()
                it.presence.isAway = true
            }
        )

        for (end in endings) {
            val phone = phoneAfterListing()
            end(phone)

            val ended = phone.perform(HOME_KEY)
            val next = phone.perform(HOME_KEY, NEXT_TASK)
            advanceUntilIdle()

            assertEquals(refused(PhoneError.CLOSED), ended)
            assertEquals(listOf(PhoneOutcome.Done(null, OPEN_BUTTON)), next)
        }
    }

    @Test
    fun shouldCloseWhatAnEarlierTaskWaitsForWhenAnotherTaskStarts() = runTest {
        val phone = pausedPhone()

        val earlier = phone.perform(TAP_OPEN)
        runCurrent()
        val next = phone.perform(HOME_KEY, NEXT_TASK)
        advanceUntilIdle()

        assertEquals(refused(PhoneError.CLOSED), earlier)
        assertEquals(listOf(PhoneOutcome.Done(null, OPEN_BUTTON)), next)
        assertEquals(listOf("press HOME", "press HOME"), phone.hands.done)
    }

    @Test
    fun shouldNotLetNumbersFromAnotherTaskReachTheScreen() = runTest {
        val phone = phoneAfterListing()
        val _ = phone.perform(HOME_KEY)
        advanceUntilIdle()

        val answers = phone.perform(TAP_OPEN, NEXT_TASK)
        advanceUntilIdle()

        assertEquals(
            listOf(PhoneOutcome.Refused(PhoneError.STALE, SCREEN_CHANGED, OPEN_BUTTON)),
            answers
        )
    }

    @Test
    fun shouldPerformActionsOneAfterTheOther() = runTest {
        val phone = phoneAfterListing()
        val acting = CompletableDeferred<Attempt>()
        phone.hands.answer = { acting.await() }

        val first = phone.perform(TAP_OPEN)
        val second = phone.perform(HOME_KEY)
        runCurrent()
        val doneMeanwhile = phone.hands.done.toList()
        acting.complete(Attempt.Done)
        advanceUntilIdle()

        assertEquals(listOf("click Open"), doneMeanwhile)
        assertEquals(listOf("click Open", "press HOME"), phone.hands.done)
        assertEquals(1 to 1, first.size to second.size)
    }

    @Test
    fun shouldGiveUpWhenTheUserDoesNotResume() = runTest {
        val phone = pausedPhone()

        val answers = phone.perform(TAP_OPEN)
        advanceTimeBy(ControlTiming.WAITING_MS)
        val early = answers.toList()
        runCurrent()

        assertEquals(emptyList<PhoneOutcome>(), early)
        assertEquals(refused(PhoneError.EXPIRED), answers)
        assertEquals(listOf("press HOME"), phone.hands.done)
    }

    @Test
    fun shouldCountTwoPausesAsOneWait() = runTest {
        val phone = pausedPhone()

        val answers = phone.perform(HOME_KEY)
        advanceTimeBy(ControlTiming.WAITING_MS / 2)
        phone.eyes.onLook = { phone.control.userTouched() }
        phone.control.resume()
        advanceTimeBy(ControlTiming.WAITING_MS / 2)
        val early = answers.toList()
        runCurrent()

        assertEquals(emptyList<PhoneOutcome>(), early)
        assertEquals(refused(PhoneError.EXPIRED), answers)
        assertEquals(listOf("press HOME"), phone.hands.done)
    }

    @Test
    fun shouldWaitAfterTheUserTouchedTheScreenUntilTheyResume() = runTest {
        val phone = phoneAfterListing()
        val _ = phone.perform(HOME_KEY)
        advanceUntilIdle()

        phone.control.userTouched()
        val answers = phone.perform(PhoneAction.PressKey(PhoneKey.BACK))
        runCurrent()
        val shown = phone.display.shown
        val doneMeanwhile = phone.hands.done.toList()
        phone.control.resume()
        advanceUntilIdle()

        assertEquals("Paused", shown)
        assertEquals(listOf("press HOME"), doneMeanwhile)
        assertEquals(listOf("press HOME", "press BACK"), phone.hands.done)
        assertEquals(listOf(PhoneOutcome.Done(null, OPEN_BUTTON)), answers)
    }

    @Test
    fun shouldPauseWhenTheUserTouchedTheScreenDuringAGesture() = runTest {
        val phone = phoneAfterListing()
        phone.hands.answer = { Attempt.Disturbed }

        val answers = phone.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(
            listOf(
                PhoneOutcome.Refused(
                    PhoneError.INTERRUPTED,
                    "The user touched the screen meanwhile. Look before doing it again.",
                    OPEN_BUTTON
                )
            ),
            answers
        )
        assertEquals("Paused", phone.display.shown)
    }

    @Test
    fun shouldTellWhenAnAppNeverAnswersAnAction() = runTest {
        val phone = phoneAfterListing()
        phone.hands.neverAnswer()

        val answers = phone.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(
            listOf(
                PhoneOutcome.Refused(
                    PhoneError.INTERRUPTED,
                    "The app took too long to answer. Look before doing it again.",
                    OPEN_BUTTON
                )
            ),
            answers
        )
    }

    @Test
    fun shouldTellWhenAnAppRefusesAnAction() = runTest {
        val phone = phoneAfterListing()
        phone.hands.answer = { Attempt.Refused("No.") }

        val answers = phone.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(
            listOf(PhoneOutcome.Refused(PhoneError.FAILED, "No.", OPEN_BUTTON)),
            answers
        )
    }

    @Test
    fun shouldTellWhenAnOpenedAppStaysAway() = runTest {
        val phone = phoneAfterListing()

        val answers = phone.perform(PhoneAction.OpenApp("Maps"))
        advanceUntilIdle()

        assertEquals(listOf("launch com.maps"), phone.hands.done)
        assertEquals(
            listOf(
                PhoneOutcome.Refused(
                    PhoneError.FAILED,
                    "The app didn't come to the front.",
                    OPEN_BUTTON
                )
            ),
            answers
        )
    }

    @Test
    fun shouldNotActBehindASheetThatStaysOpen() = runTest {
        val phone = phoneAfterListing()
        phone.presence.closesSheet = false

        val answers = phone.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(
            listOf(PhoneOutcome.Refused(PhoneError.FAILED, "Apollo's own window didn't close.")),
            answers
        )
        assertEquals(emptyList<String>(), phone.hands.done)
    }

    @Test
    fun shouldNotActOnASheetThatWasOpenedAgainDuringAPause() = runTest {
        val phone = pausedPhone()

        val answers = phone.perform(HOME_KEY)
        runCurrent()
        phone.presence.closesSheet = false
        phone.control.resume()
        advanceUntilIdle()

        assertEquals(
            listOf(PhoneOutcome.Refused(PhoneError.FAILED, "Apollo's own window didn't close.")),
            answers
        )
        assertEquals(listOf("press HOME"), phone.hands.done)
    }

    @Test
    fun shouldNameTheButtonThatAGestureInTheMiddleOfAListTouches() = runTest {
        val middle = ScreenArea(0, 1150, 1080, 1250)
        val list =
            list(button("Account", bounds = row(1)), button("Delete account", bounds = middle))

        for (gesture in listOf(TapGesture.TAP, TapGesture.DOUBLE_TAP, TapGesture.LONG_PRESS)) {
            val phone = FakePhone(this)
            phone.show(list)
            val _ = phone.describe()
            runCurrent()

            val answers = phone.perform(PhoneAction.Tap(TapTarget.Element(1), gesture))
            advanceUntilIdle()

            assertEquals(listOf("$gesture at 540,1200"), phone.hands.done)
            assertEquals(
                listOf("Delete account"),
                answers.map { (it as PhoneOutcome.Done).target }
            )
        }
    }

    @Test
    fun shouldLeaveTheChoiceOfAnAppForALinkToTheUser() = runTest {
        val phone = phoneAfterListing()
        phone.apps.linkHandler = LinkHandler.Chooser
        val link = PhoneAction.OpenLink("https://example.com/a")

        val opened = phone.perform(link)
        runCurrent()
        phone.show(button("Maps"), packageName = "android")
        advanceUntilIdle()
        val tapped = phone.perform(PhoneAction.PressKey(PhoneKey.BACK))
        advanceUntilIdle()

        assertEquals(listOf("launch https://example.com/a"), phone.hands.done)
        assertEquals(
            listOf(
                PhoneOutcome.Done(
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
            listOf(PhoneError.FORBIDDEN),
            tapped.map { (it as PhoneOutcome.Refused).error }
        )
    }

    private val hiddenMail = ScreenDescription(
        "Mail",
        "This app hides its screen from pictures, so Apollo doesn't read it or do anything " +
            "in it. Going back, going home and opening another app still work."
    )

    @Test
    fun shouldNeverDescribeAnAppThatHidesItsScreen() = runTest {
        val phone = FakePhone(this)
        phone.eyes.hidingApps = setOf(MAIL_APP.packageName)

        val descriptions = List(2) { phone.describe().also { runCurrent() } }

        assertEquals(List(2) { listOf(hiddenMail) }, descriptions)
    }

    @Test
    fun shouldDoNothingInAnAppThatHidesItsScreen() = runTest {
        val place = PicturePoint(350, 700)
        val actions = listOf(
            TAP_OPEN,
            PhoneAction.Tap(TapTarget.Point(place), TapGesture.TAP),
            PhoneAction.Swipe(place, PicturePoint(350, 100), hold = false),
            PhoneAction.TypeText("Hi", null, replace = false, submit = true),
            PhoneAction.Scroll(ScrollDirection.DOWN, element = null),
            PhoneAction.PressKey(PhoneKey.ENTER)
        )

        for (action in actions) {
            val phone = FakePhone(this)
            phone.show(button("Open"), focusedField("Message"))
            val _ = phone.look()
            runCurrent()
            phone.control.onPicture(PictureStep.TAKEN)
            phone.eyes.hidingApps = setOf(MAIL_APP.packageName)

            val answers = phone.perform(action)
            advanceUntilIdle()

            assertEquals(
                listOf(PhoneOutcome.Refused(PhoneError.FORBIDDEN, hiddenMail.elements)),
                answers
            )
            assertEquals(emptyList<String>(), phone.hands.done)
        }
    }

    @Test
    fun shouldLeaveAnAppThatHidesItsScreen() = runTest {
        val phone = FakePhone(this)
        phone.eyes.hidingApps = setOf(MAIL_APP.packageName)

        val back = phone.perform(PhoneAction.PressKey(PhoneKey.BACK))
        val home = phone.perform(HOME_KEY)
        advanceUntilIdle()
        val opened = phone.perform(PhoneAction.OpenApp("Maps"))
        runCurrent()
        phone.show(button("Open"), packageName = MAPS_APP.packageName)
        advanceUntilIdle()

        assertEquals(listOf("press BACK", "press HOME", "launch com.maps"), phone.hands.done)
        assertEquals(
            listOf(
                PhoneOutcome.Done(null, hiddenMail),
                PhoneOutcome.Done(null, hiddenMail),
                PhoneOutcome.Done("Maps", ScreenDescription("Maps", "[1] button \"Open\""))
            ),
            back + home + opened
        )
    }

    @Test
    fun shouldForgetTheNumbersAndPicturesOfAnAppOnceItHidesItsScreen() = runTest {
        val phone = FakePhone(this)
        val _ = phone.look()
        runCurrent()
        phone.control.onPicture(PictureStep.TAKEN)
        phone.eyes.hidingApps = setOf(MAIL_APP.packageName)
        val _ = phone.describe()
        runCurrent()
        phone.eyes.hidingApps = emptySet()

        val tapped = phone.perform(TAP_OPEN)
        advanceUntilIdle()
        val touched = phone.perform(
            PhoneAction.Tap(TapTarget.Point(PicturePoint(350, 700)), TapGesture.TAP)
        )
        advanceUntilIdle()

        assertEquals(
            List(2) { PhoneError.STALE },
            (tapped + touched).map { (it as PhoneOutcome.Refused).error }
        )
        assertEquals(emptyList<String>(), phone.hands.done)
    }

    @Test
    fun shouldDescribeNothingWhileTheUserIsInApollo() = runTest {
        val phone = FakePhone(this)
        phone.presence.isAway = false

        val answers = phone.describe()

        assertEquals(listOf<ScreenDescription?>(null), answers)
        phone.assertNothingLeft()
    }
}
