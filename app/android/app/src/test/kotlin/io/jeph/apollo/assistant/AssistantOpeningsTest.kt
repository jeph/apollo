package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.OrbPlace
import org.junit.Assert.assertEquals
import org.junit.Test

class AssistantOpeningsTest {
    private val log = mutableListOf<Any?>()
    private var lastChat: String? = "lunch"
    private var dismissed = false
    private val openings = AssistantOpenings(
        send = { method, arguments -> log += method to arguments },
        lastChat = { lastChat },
        dismissed = { dismissed }
    )

    private fun askForState() = openings.report { _, opening -> log += "state" to opening }

    private fun AssistantOpenings.opened(resume: Boolean) = opened(resume, startsOver = false)

    @Test
    fun shouldAnnounceEachOpeningAndClosingOnceDartIsRunning() {
        askForState()
        openings.opened(resume = false)
        openings.closed()
        openings.opened(resume = true)

        assertEquals(listOf("state" to null, OPENED, CLOSED, RESUMED), log)
    }

    @Test
    fun shouldReportAColdOpeningOnlyThroughTheFirstState() {
        openings.opened(resume = true)
        askForState()
        askForState()
        openings.closed()

        assertEquals(listOf("state" to RESUMED.second, "state" to null, CLOSED), log)
    }

    @Test
    fun shouldResumeTheChatThatIsLastWhenDartHearsOfTheOpening() {
        openings.opened(resume = true)
        lastChat = "travel"
        askForState()

        assertEquals(
            listOf<Any?>("state" to opening(resume = true, chat = "travel")),
            log
        )
    }

    @Test
    fun shouldTellWhenTheAssistantStartsOver() {
        askForState()
        openings.opened(resume = false, startsOver = true)
        openings.closed()
        openings.opened(resume = false, startsOver = false)

        assertEquals(
            listOf(
                "state" to null,
                "opened" to opening(resume = false, startsOver = true),
                CLOSED,
                OPENED
            ),
            log
        )
    }

    @Test
    fun shouldStillStartOverAfterASecondGestureBeforeDartStarted() {
        openings.opened(resume = false, startsOver = true)
        openings.opened(resume = false, startsOver = false)
        askForState()

        assertEquals(
            listOf<Any?>("state" to opening(resume = false, startsOver = true)),
            log
        )
    }

    @Test
    fun shouldAnnounceAnotherGestureWhileTheSheetStaysOpen() {
        askForState()
        openings.opened(resume = true)
        openings.opened(resume = false)
        openings.closed()

        assertEquals(listOf("state" to null, RESUMED, OPENED, CLOSED), log)
    }

    @Test
    fun shouldStaySilentAboutASheetThatClosedBeforeDartStarted() {
        openings.opened(resume = false)
        openings.closed()
        askForState()

        assertEquals(listOf<Any?>("state" to null), log)
    }

    @Test
    fun shouldReportAnEarlyOpeningInsideApolloThroughTheFirstState() {
        openings.opened(resume = false, startsOver = false, inApp = true)
        askForState()

        assertEquals(listOf<Any?>("state" to IN_APP.second), log)
    }

    @Test
    fun shouldTellAnOpeningInsideApolloFromOneOverOtherApps() {
        askForState()
        openings.opened(resume = false)
        openings.closed()
        openings.opened(resume = false, startsOver = false, inApp = true)

        assertEquals(listOf("state" to null, OPENED, CLOSED, IN_APP), log)
        assertEquals(false to true, openings.open to openings.openInApp)
    }

    @Test
    fun shouldTellWhereTheBubbleIsBeforeTheClosing() {
        askForState()
        openings.opened(resume = false)
        openings.leaving(OrbPlace(centerX = 819f, centerY = 1110.5f, diameter = 136.5f))
        openings.closed()

        val bubble = mapOf("centerX" to 819.0, "centerY" to 1110.5, "diameter" to 136.5)
        assertEquals(listOf("state" to null, OPENED, "leaving" to bubble, CLOSED), log)
    }

    @Test
    fun shouldReportADismissalOnlyIfDartMissedIt() {
        val reports = mutableListOf<Boolean>()
        dismissed = true

        repeat(2) { openings.report { missedDismissal, _ -> reports += missedDismissal } }

        assertEquals(listOf(true, false), reports)
    }

    private companion object {
        val OPENED = "opened" to opening(resume = false)
        val RESUMED = "opened" to opening(resume = true, chat = "lunch")
        val IN_APP = "opened" to opening(resume = false, isInApp = true)
        val CLOSED = "closed" to null

        fun opening(
            resume: Boolean,
            startsOver: Boolean = false,
            isInApp: Boolean = false,
            chat: String? = null
        ) = mapOf(
            "resume" to resume,
            "startsOver" to startsOver,
            "isInApp" to isInApp,
            "chat" to chat
        )
    }
}
