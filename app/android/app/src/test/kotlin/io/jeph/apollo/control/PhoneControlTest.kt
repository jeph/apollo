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

    @Test
    fun shouldTapAndTellWhatTheScreenShowsAfterwards() = runTest {
        val phone = phoneAfterListing(MAIL_APP)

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
    fun shouldActOnceTheUserAllowsTheApp() = runTest {
        val phone = phoneAfterListing()

        val answers = phone.perform(TAP_OPEN)
        runCurrent()
        val doneBeforeAnswer = phone.hands.done.toList()
        phone.display.answer(Answer.ALLOW)
        advanceUntilIdle()

        assertEquals(listOf(Question.ControlApp("Mail", offersAlways = true)), phone.display.asked)
        assertEquals(emptyList<String>(), doneBeforeAnswer)
        assertEquals(listOf("click Open"), phone.hands.done)
        assertEquals(listOf(PhoneOutcome.Done("Open", OPEN_BUTTON)), answers)
    }

    @Test
    fun shouldNotAskAgainInATaskWhoseUserRefused() = runTest {
        val phone = phoneAfterListing()

        val first = phone.perform(TAP_OPEN)
        runCurrent()
        phone.display.answer(Answer.REFUSE)
        advanceUntilIdle()
        val second = phone.perform(TAP_OPEN)
        advanceUntilIdle()

        assertEquals(
            listOf("The user doesn't want Apollo to control this app.") to
                listOf("The user has refused this for the current task."),
            first.details() to second.details()
        )
        assertEquals(1, phone.display.asked.size)
        assertEquals(emptyList<String>(), phone.hands.done)
    }

    private fun List<PhoneOutcome>.details() = map { outcome ->
        (outcome as PhoneOutcome.Refused).also { assertEquals(PhoneError.DECLINED, it.error) }
            .detail
    }

    @Test
    fun shouldNotActWhenTheScreenChangedDuringAQuestion() = runTest {
        val phone = phoneAfterListing()

        val answers = phone.perform(TAP_OPEN)
        runCurrent()
        phone.show(button("Delete"))
        phone.display.answer(Answer.ALLOW)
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
        assertEquals(emptyList<String>(), phone.hands.done)
    }

    @Test
    fun shouldAnswerOnceAndDoNothingWhenEndedDuringAQuestion() = runTest {
        val endings = listOf<Pair<PhoneError, (FakePhone) -> Unit>>(
            PhoneError.STOPPED to { it.control.finish(PhoneError.STOPPED) },
            PhoneError.CLOSED to { it.control.end() },
            PhoneError.OFF to { it.control.end(PhoneError.OFF) }
        )

        for ((error, end) in endings) {
            val phone = phoneAfterListing()
            val answers = phone.perform(TAP_OPEN)
            runCurrent()
            end(phone)
            end(phone)
            advanceUntilIdle()

            assertEquals(refused(error), answers)
            assertEquals(emptyList<String>(), phone.hands.done)
            phone.assertNothingLeft()
        }
    }

    @Test
    fun shouldAnswerOnceAndDoNothingWhenEndedWhilePaused() = runTest {
        val endings = listOf<Pair<PhoneError, (FakePhone) -> Unit>>(
            PhoneError.STOPPED to { it.control.finish(PhoneError.STOPPED) },
            PhoneError.CLOSED to { it.control.end() },
            PhoneError.OFF to { it.control.end(PhoneError.OFF) }
        )

        for ((error, end) in endings) {
            val phone = phoneAfterListing(MAIL_APP)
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
            val phone = phoneAfterListing(MAIL_APP)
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
        val phone = phoneAfterListing(MAIL_APP)

        val answers = phone.perform(TAP_OPEN)
        runCurrent()
        phone.presence.isAway = false
        advanceUntilIdle()

        assertEquals(refused(PhoneError.INTERRUPTED), answers)
    }

    @Test
    fun shouldNotActOnceThePhoneIsLockedDuringAQuestion() = runTest {
        val phone = phoneAfterListing()

        val answers = phone.perform(TAP_OPEN)
        runCurrent()
        phone.presence.isAway = false
        phone.display.answer(Answer.ALLOW)
        advanceUntilIdle()

        assertEquals(refused(PhoneError.CLOSED), answers)
        assertEquals(emptyList<String>(), phone.hands.done)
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
            val phone = phoneAfterListing(MAIL_APP)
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
            val phone = phoneAfterListing(MAIL_APP)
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
        val phone = phoneAfterListing()

        val earlier = phone.perform(TAP_OPEN)
        runCurrent()
        val next = phone.perform(HOME_KEY, NEXT_TASK)
        advanceUntilIdle()

        assertEquals(refused(PhoneError.CLOSED), earlier)
        assertEquals(listOf(PhoneOutcome.Done(null, OPEN_BUTTON)), next)
        assertEquals(listOf("press HOME"), phone.hands.done)
    }

    @Test
    fun shouldNotLetNumbersFromAnotherTaskReachTheScreen() = runTest {
        val phone = phoneAfterListing(MAIL_APP)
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
        val phone = phoneAfterListing(MAIL_APP)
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
    fun shouldGiveUpOnAQuestionThatStaysOpen() = runTest {
        val phone = phoneAfterListing()

        val answers = phone.perform(TAP_OPEN)
        advanceTimeBy(ControlTiming.WAITING_MS)
        val early = answers.toList()
        runCurrent()

        assertEquals(emptyList<PhoneOutcome>(), early)
        assertEquals(refused(PhoneError.EXPIRED), answers)
        assertEquals(false, phone.display.isAsking)
        assertEquals(emptyList<String>(), phone.hands.done)
    }

    @Test
    fun shouldCountAPauseAndAQuestionAsOneWait() = runTest {
        val phone = phoneAfterListing()
        val _ = phone.perform(TAP_OPEN)
        runCurrent()
        phone.display.answer(Answer.WITHDRAWN)
        phone.control.userTouched()
        advanceUntilIdle()

        val answers = phone.perform(TAP_OPEN)
        advanceTimeBy(ControlTiming.WAITING_MS / 2)
        phone.control.resume()
        advanceTimeBy(ControlTiming.WAITING_MS / 2)
        val isAsking = phone.display.isAsking
        runCurrent()

        assertEquals(true, isAsking)
        assertEquals(refused(PhoneError.EXPIRED), answers)
    }

    @Test
    fun shouldWaitAfterTheUserTouchedTheScreenUntilTheyResume() = runTest {
        val phone = phoneAfterListing(MAIL_APP)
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
        val phone = phoneAfterListing(MAIL_APP)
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
        val phone = phoneAfterListing(MAIL_APP)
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
        val phone = phoneAfterListing(MAIL_APP)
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
        val phone = phoneAfterListing(MAIL_APP, MAPS_APP)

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
        val phone = phoneAfterListing(MAIL_APP)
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
    fun shouldNotActOnASheetThatWasOpenedAgainDuringAQuestion() = runTest {
        val phone = phoneAfterListing()

        val answers = phone.perform(TAP_OPEN)
        runCurrent()
        phone.presence.closesSheet = false
        phone.display.answer(Answer.ALLOW)
        advanceUntilIdle()

        assertEquals(
            listOf(PhoneOutcome.Refused(PhoneError.FAILED, "Apollo's own window didn't close.")),
            answers.map { (it as PhoneOutcome.Refused).copy(screen = null) }
        )
        assertEquals(emptyList<String>(), phone.hands.done)
    }

    @Test
    fun shouldAskAboutTheButtonInTheMiddleOfAListLikeForATapOnIt() = runTest {
        val middle = ScreenArea(0, 1150, 1080, 1250)
        val list =
            list(button("Account", bounds = row(1)), button("Delete account", bounds = middle))
        val gestures = mapOf(
            TapGesture.TAP to Question.TapElement("Mail", "Delete account"),
            TapGesture.DOUBLE_TAP to
                Question.PerformAction("Mail", "Delete account", "Double-tap"),
            TapGesture.LONG_PRESS to
                Question.PerformAction("Mail", "Delete account", "Press and hold")
        )

        for ((gesture, question) in gestures) {
            val asked = listOf(1, 3).map { number ->
                val phone = FakePhone(this)
                phone.show(list)
                val _ = phone.describe()
                runCurrent()
                val _ = phone.perform(PhoneAction.Tap(TapTarget.Element(number), gesture))
                runCurrent()
                phone.control.end()
                phone.display.asked.toList() to phone.hands.done.toList()
            }

            assertEquals(List(2) { listOf(question) to emptyList<String>() }, asked)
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
        assertEquals(emptyList<Question>(), phone.display.asked)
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

    @Test
    fun shouldOnlyDescribeAppsThatHideTheirScreenOnceTheyAreAllowed() = runTest {
        val phone = FakePhone(this, allowed = emptyList())
        phone.eyes.hidingApps = setOf(MAIL_APP.packageName)

        val hidden = phone.describe()
        advanceUntilIdle()
        val _ = phone.perform(PhoneAction.PressKey(PhoneKey.BACK))
        runCurrent()
        phone.display.answer(Answer.ALLOW)
        advanceUntilIdle()
        val allowed = phone.describe()
        advanceUntilIdle()

        assertEquals(listOf<ScreenDescription?>(null), hidden)
        assertEquals(listOf(OPEN_BUTTON), allowed)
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
