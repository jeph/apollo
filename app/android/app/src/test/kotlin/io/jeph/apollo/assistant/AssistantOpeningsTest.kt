package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Test

class AssistantOpeningsTest {
    private val log = mutableListOf<Any?>()
    private var lastChat: String? = "lunch"
    private val openings = AssistantOpenings(
        send = { method, arguments -> log += method to arguments },
        lastChat = { lastChat }
    )

    private fun askForState() = openings.report { log += "state" to it }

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
            listOf<Any?>("state" to mapOf("resume" to true, "open" to true, "chat" to "travel")),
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
    fun shouldAnnounceAnEarlyGestureInsideApolloAfterTheFirstState() {
        openings.requestedInApp()
        askForState()

        assertEquals(listOf("state" to null, REQUESTED_IN_APP), log)
    }

    @Test
    fun shouldTellAGestureInsideApolloFromAnOpening() {
        askForState()
        openings.opened(resume = false)
        openings.closed()
        openings.requestedInApp()

        assertEquals(listOf("state" to null, OPENED, CLOSED, REQUESTED_IN_APP), log)
    }

    private companion object {
        val OPENED = "opened" to mapOf("resume" to false, "open" to true, "chat" to null)
        val RESUMED = "opened" to mapOf("resume" to true, "open" to true, "chat" to "lunch")
        val REQUESTED_IN_APP =
            "opened" to mapOf("resume" to false, "open" to false, "chat" to null)
        val CLOSED = "closed" to null
    }
}
