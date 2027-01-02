package io.jeph.apollo.pilot.desktop

import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.drawing.Step
import io.jeph.apollo.pilot.Freedom
import io.jeph.apollo.pilot.PictureFrame
import io.jeph.apollo.pilot.QuestionView
import io.jeph.apollo.pilot.list
import io.jeph.apollo.pilot.number
import io.jeph.apollo.pilot.text
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject

private const val PIXEL_RATIO = 1.5f
private const val NTP_AHEAD_MS = 2_208_988_800_000L
private const val MOVE = """{"type":"move","x":100,"y":50}"""
private const val CLICK = """{"type":"click"}"""
private const val LINE = """{"type":"ink","gesture":"stroke","points":[[10,10],[20,20]]}"""
private const val CONFIRM = """{"type":"confirm","at":[100,50],"title":"Send","ms":5000}"""

class DesktopPilotTest {
    private val pilot = DesktopPilot(
        PictureFrame(width = 1_000, height = 500),
        ScreenArea(0, 0, 2_000, 1_000)
    ).apply { freedom = Freedom.USE }

    /** How Dart answers. Steps without an answer stay open. */
    private val answers = mutableMapOf<String, JsonElement>(
        "moveTo" to JsonNull,
        "pressButton" to JsonNull,
        "releaseButton" to JsonNull,
        "pressKey" to JsonNull,
        "releaseKey" to JsonNull,
        "type" to JsonNull,
        "removeQuestion" to JsonNull
    )
    private val open = mutableMapOf<String, Long>()
    private val sent = mutableListOf<JsonObject>()

    /** Steps that are about Skydive's own messages are left out. */
    private val done = mutableListOf<String>()

    private fun take(now: Long = 0, event: String? = null) {
        pilot.advance(now)
        event?.let { pilot.take(Json.parseToJsonElement(it).jsonObject) }
        pilot.advance(now)
        while (true) {
            carryOut(pilot.firstStep ?: return)
            pilot.advance(now)
        }
    }

    private fun carryOut(step: JsonObject) {
        pilot.steps.removeFirst()
        val what = step.text("do")!!
        if (what == "send") {
            sent += Json.parseToJsonElement(step.text("message")!!).jsonObject
        } else {
            done += what
        }
        val answer = answers[what]
        val number = step.number("step")?.toLong() ?: return
        if (answer == null) open[what] = number else pilot.answer(number, answer)
    }

    private fun order(vararg commands: String, now: Long = 0) = tell(
        commands.withIndex().joinToString(
            prefix = """{"type":"computer.commands","updates":[""",
            postfix = "]}"
        ) { (id, command) -> """{"op":"ready","command_id":"$id","command":$command}""" },
        now
    )

    private fun tell(message: String, now: Long = 0) =
        take(now, """{"event":"received","message":${JsonPrimitive(message)}}""")

    private fun use(tool: String, argument: String) = tell(
        """{"type":"tool.call","call_id":"7","name":"$tool","arguments":{"any":"$argument"}}"""
    )

    private val results get() = sent.flatMap { it.list("results") }
        .map { it.jsonObject.run { "${text("command_id")} ${text("code") ?: text("status")}" } }

    private val toolAnswer get() = sent.last().run { "${text("status")}: ${text("output")}" }

    @Test
    fun shouldClickAndReportItAndAskForAPicture() {
        take(event = """{"event":"started"}""")
        order(MOVE, CLICK)

        assertEquals(listOf("0 succeeded", "1 succeeded"), results)
        assertEquals(
            listOf(
                "acted",
                "moveTo",
                "castMagic",
                "pressButton",
                "releaseButton",
                "sendPicture"
            ),
            done
        )
    }

    /** Skydive decided on a picture of [time] by WebRTC's clock. */
    private fun orderClick(time: Long, now: Long) {
        val update = """"op":"ready","command_id":"0","command":$CLICK"""
        val seenAt = """"input_video_capture_ntp_ms":${time + NTP_AHEAD_MS}"""
        tell("""{"type":"computer.commands","updates":[{$update,$seenAt}]}""", now)
    }

    @Test
    fun shouldJudgeThePictureOfAnEarlyCommandOnceTheClockIsKnown() {
        take(event = """{"event":"started"}""")
        take(now = 600, """{"event":"userActed","input":"scroll"}""")
        done.clear()
        orderClick(time = 100_500, now = 1_000)
        tell("""{"type":"session.created","info":"computer.commands"}""", now = 1_000)
        assertEquals(listOf("passOn"), done)

        take(now = 1_200, """{"event":"clockShowed","time":101200}""")

        assertEquals(listOf("0 user_input"), results)
    }

    @Test
    fun shouldNeverAskAQuestionWithdrawnWhileWaitingForTheClock() {
        take(event = """{"event":"started"}""")
        val seenAt = """"input_video_capture_ntp_ms":${NTP_AHEAD_MS + 100_500}"""
        val question = """"op":"ready","command_id":"ask","command":$CONFIRM"""
        tell("""{"type":"computer.commands","updates":[{$question,$seenAt}]}""")
        order("""{"type":"confirm.cancel"}""", now = 100)

        take(now = 200, """{"event":"clockShowed","time":100600}""")
        take(now = 6_000)

        assertEquals(listOf("ask review_cancelled", "0 succeeded"), results)
        assertEquals(emptyList(), done.filter { it == "showQuestion" || it == "pressButton" })
    }

    @Test
    fun shouldNotWaitForTheClockForEver() {
        take(event = """{"event":"started"}""")
        orderClick(time = 100_500, now = 1_000)
        take(now = 3_499)
        assertEquals(emptyList(), results)

        take(now = 3_500)

        assertEquals(listOf("0 succeeded"), results)
    }

    @Test
    fun shouldBeginOnceTheSheetHasGone() {
        val pilot = DesktopPilot(PictureFrame(1_000, 500), ScreenArea(0, 0, 2_000, 1_000))

        fun take(now: Long, event: String) {
            pilot.advance(now)
            pilot.take(Json.parseToJsonElement(event).jsonObject)
            pilot.advance(now)
        }

        fun receive(now: Long, message: String) =
            take(now, """{"event":"received","message":${JsonPrimitive(message)}}""")
        take(now = 0, """{"event":"started"}""")
        take(now = 0, """{"event":"freedom","freedom":"nothing"}""")
        receive(
            now = 100,
            """{"type":"tool.call","call_id":"7","name":"open_app","arguments":{"name":"Mail"}}"""
        )
        take(now = 200, """{"event":"userActed","input":"pointer"}""")
        assertEquals(null, pilot.firstStep)

        take(now = 900, """{"event":"freedom","freedom":"use"}""")

        assertEquals("acted", pilot.firstStep?.text("do"))
    }

    @Test
    fun shouldDropACommandThatStillWaitsWhenTheUserTakesOver() {
        take(event = """{"event":"started"}""")
        orderClick(time = 100_500, now = 1_000)

        take(now = 1_100, """{"event":"userActed","input":"button"}""")
        take(now = 5_000)

        assertEquals(0, done.count { it == "pressButton" })
        assertContains(sent.last().text("text")!!, "do nothing more until the user speaks")
    }

    @Test
    fun shouldLetGoOfAKeyAfterAMissedClick() {
        take(event = """{"event":"started"}""")
        answers["pressButton"] = JsonPrimitive("blocked")
        order(
            """{"type":"hold","key":"cmd"}""",
            CLICK,
            """{"type":"press","key":"q"}""",
            """{"type":"release"}"""
        )

        assertEquals(1, done.count { it == "pressKey" })
        assertContains(done.dropWhile { it != "pressButton" }, "releaseAll")
        assertEquals(
            emptyList(),
            sent.single { it.text("type") == "computer.command.results" }.list("held_modifiers")
        )
    }

    @Test
    fun shouldStopAtOnceWhenTheUserTakesOver() {
        take(event = """{"event":"started"}""")
        order(LINE, """{"type":"sleep","ms":1000}""", CLICK)
        take(now = 500, """{"event":"userActed","input":"button"}""")
        take(now = 2_000)

        assertEquals("redrawInk", done.first { "Ink" in it })
        assertContains(done, "releaseAll")
        assertEquals(0, done.count { it == "pressButton" })
        assertContains(sent.last().text("text")!!, "do nothing more until the user speaks")
    }

    @Test
    fun shouldOnlyTakeTheMouseBackWhenThePointerMovesWhileSkydiveRests() {
        take(event = """{"event":"started"}""")
        order(LINE, MOVE)
        done.clear()
        sent.clear()

        take(event = """{"event":"userActed","input":"pointer"}""")
        assertEquals(emptyList<Any>(), done + sent)

        order(CLICK)
        assertEquals(listOf("moveTo", "pressButton"), done.filter { it in answers }.take(2))
    }

    @Test
    fun shouldStopWhenThePointerMovesWhileSkydiveWorks() {
        take(event = """{"event":"started"}""")
        order("""{"type":"sleep","ms":1000}""", CLICK)
        take(now = 500, """{"event":"userActed","input":"pointer"}""")
        take(now = 2_000)

        assertEquals(0, done.count { it == "pressButton" })
    }

    @Test
    fun shouldDoNothingWhileTheUserHoldsAButton() {
        take(event = """{"event":"started"}""")
        take(now = 1_000, """{"event":"userActed","input":"button"}""")
        take(now = 1_500, """{"event":"userActed","input":"pointer"}""")
        order("""{"type":"text","text":"Hi"}""", CLICK, now = 2_000)
        use("open_app", "Mail")

        assertEquals(listOf("0 user_input", "1 user_input"), results)
        assertContains(toolAnswer, "failed: The user is using the mouse")
        val harmless = setOf("acted", "passOn", "redrawInk", "releaseAll", "sendPicture")
        assertEquals(emptyList(), done - harmless)
    }

    @Test
    fun shouldReleaseHeldInputWithoutDroppingADragOnAnOldRelease() {
        take(event = """{"event":"started"}""")
        take(event = """{"event":"clockShowed","time":100000}""")
        take(now = 100, """{"event":"userActed","input":"key"}""")
        order("""{"type":"hold","key":"shift"}""", """{"type":"drag"}""", now = 300)
        assertContains(done, "pressKey")
        assertContains(done, "pressButton")
        done.clear()
        val seenAt = """"input_video_capture_ntp_ms":${NTP_AHEAD_MS + 100_099}"""
        val release = """"op":"ready","command_id":"up","command":{"type":"release"}"""

        tell("""{"type":"computer.commands","updates":[{$release,$seenAt}]}""", now = 400)
        take(now = 600)

        assertEquals(listOf("releaseAll"), done - setOf("acted", "sendPicture"))
        assertEquals("up user_input", results.last())
        assertEquals(emptyList(), sent.last().list("held_modifiers"))
    }

    @Test
    fun shouldNotClickByAPictureFromBeforeTheUserLetGo() {
        take(event = """{"event":"started"}""")
        take(event = """{"event":"clockShowed","time":100000}""")
        take(now = 1_000, """{"event":"userActed","input":"button"}""")
        take(now = 3_000, """{"event":"userActed","input":"release"}""")

        orderClick(time = 102_900, now = 3_200)
        orderClick(time = 103_200, now = 3_300)

        assertEquals(listOf("0 user_input", "0 succeeded"), results)
    }

    @Test
    fun shouldTakeAQuestionBackWhenTheUserDragsSomething() {
        take(event = """{"event":"started"}""")
        answers["showQuestion"] = JsonPrimitive(QuestionView.WHOLE.ordinal)
        order(CONFIRM)

        take(now = 500, """{"event":"userActed","input":"button"}""")
        take(now = 600, """{"event":"userActed","input":"pointer"}""")
        take(now = 9_000)

        assertContains(done, "cancelConfirm")
        assertEquals(0, done.count { it == "pressButton" })
    }

    @Test
    fun shouldNotStartAToolThatStillWaitsWhenTheUserTakesOver() {
        val waiting = DesktopPilot(PictureFrame(1_000, 500), ScreenArea(0, 0, 2_000, 1_000))
        waiting.start()
        waiting.receive(
            """{"type":"tool.call","call_id":"7","name":"open_app","arguments":{"name":"Mail"}}"""
        )
        waiting.userActed(UserInput.BUTTON)
        waiting.advance(10_000)

        val message = waiting.firstStep!!.text("message")!!
        assertEquals("send", waiting.firstStep!!.text("do"))
        assertEquals("failed", Json.parseToJsonElement(message).jsonObject.text("status"))
        waiting.steps.removeFirst()
        assertEquals("redrawInk", waiting.firstStep!!.text("do"))
        waiting.steps.removeFirst()
        assertEquals(null, waiting.firstStep)
    }

    @Test
    fun shouldLetGoWhenTheUserTakesOverBetweenTwoOrders() {
        take(event = """{"event":"started"}""")
        listOf("""{"type":"hold","key":"cmd"}""", """{"type":"drag"}""").forEach {
            order(it)
            done.clear()
            take(event = """{"event":"userActed","input":"key"}""")

            assertEquals(listOf("releaseAll"), done - "redrawInk", it)
            assertContains(sent.last().text("text")!!, "what you held was let go")
        }
        sent.clear()

        take(event = """{"event":"userActed","input":"key"}""")

        assertEquals(emptyList(), sent)
    }

    @Test
    fun shouldCloseAQuestionThatTheUserNoLongerNeedsToAnswer() {
        take(event = """{"event":"started"}""")
        answers["showQuestion"] = JsonPrimitive(QuestionView.WHOLE.ordinal)
        order(CONFIRM, CLICK)
        assertContains(done, "awaitAnswer")

        take(now = 500, """{"event":"userActed","input":"button"}""")

        assertContains(done, "cancelConfirm")
        assertEquals(0, done.count { it == "pressButton" })
    }

    @Test
    fun shouldClickOnlyAfterTheUserAgreed() {
        take(event = """{"event":"started"}""")
        answers["showQuestion"] = JsonPrimitive(QuestionView.WHOLE.ordinal)
        answers["awaitAnswer"] = JsonPrimitive(false)
        order(CONFIRM)
        assertEquals(0, done.count { it == "pressButton" })

        answers["awaitAnswer"] = JsonPrimitive(true)
        order(CONFIRM)
        assertEquals(1, done.count { it == "pressButton" })
    }

    @Test
    fun shouldLetTheUserReachForTheCardAndClickOnceTheHandRests() {
        take(event = """{"event":"started"}""")
        answers["showQuestion"] = JsonPrimitive(QuestionView.WHOLE.ordinal)
        order(CONFIRM)
        take(now = 900, """{"event":"userActed","input":"pointer"}""")
        pilot.answer(open.getValue("awaitAnswer"), JsonPrimitive(true))
        take(now = 1_000)
        take(now = 1_100, """{"event":"userActed","input":"pointer"}""")
        take(now = 1_399)
        assertEquals(emptyList(), done.filter { it == "cancelConfirm" || it == "pressButton" })
        done.clear()

        take(now = 1_400)

        assertEquals(listOf("moveTo", "pressButton"), done.filter { it in answers }.take(2))
    }

    @Test
    fun shouldClickWithoutAnAnswerOnlyOnceTheTimeIsUp() {
        take(event = """{"event":"started"}""")
        answers["showQuestion"] = JsonPrimitive(QuestionView.WHOLE.ordinal)
        order(CONFIRM)
        (1L..4L).forEach { take(now = it * 1_000) }
        assertEquals(0, done.count { it == "pressButton" })

        take(now = 5_000)
        assertEquals(1, done.count { it == "pressButton" })
        assertContains(done, "cancelConfirm")
    }

    @Test
    fun shouldNotClickWhenTheQuestionCannotBeRead() {
        take(event = """{"event":"started"}""")
        answers["showQuestion"] = JsonPrimitive(QuestionView.CUT_OFF.ordinal)
        order(CONFIRM)
        (1L..10L).forEach { take(now = it * 1_000) }
        answers["showQuestion"] = JsonPrimitive(QuestionView.NOTHING.ordinal)
        order(CONFIRM, now = 10_000)
        (11L..20L).forEach { take(now = it * 1_000) }

        assertEquals(0, done.count { it == "pressButton" })
    }

    @Test
    fun shouldOpenAppsByTheNamesThatDartKnows() {
        answers["listApps"] = Json.parseToJsonElement(
            """[{"id":"/Mail.app","names":["E-Mail","Mail"],"isApollo":false}]"""
        )
        answers["openApp"] = JsonNull
        use("open_app", "mail")
        assertEquals("succeeded: E-Mail is opening.", toolAnswer)

        answers["openApp"] = JsonPrimitive("notFound")
        use("open_app", "mail")
        assertEquals("failed: This app isn't there any more.", toolAnswer)
    }

    @Test
    fun shouldNotUseApolloItself() {
        take(event = """{"event":"freedom","freedom":"nothing"}""")
        use("read_screen", "")

        assertEquals("failed: Apollo's own window or the lock screen is open.", toolAnswer)
        assertEquals(0, done.count { it == "readScreen" })
    }

    @Test
    fun shouldReadTheScreenLineByLine() {
        answers["readScreen"] = JsonObject(
            mapOf(
                "frontApp" to JsonPrimitive("Notes"),
                "lines" to JsonArray(listOf("Milk", "Eggs").map(::JsonPrimitive))
            )
        )
        use("read_screen", "")
        assertEquals("succeeded: Notes\nMilk\nEggs", toolAnswer)

        answers["readScreen"] = JsonPrimitive("notAllowed")
        use("read_screen", "")
        assertEquals("failed: The user hasn't let Apollo see the screen.", toolAnswer)
    }

    @Test
    fun shouldPassOnWhatIsNotAboutTheScreen() {
        tell("""{"type":"session.created"}""")
        tell("no JSON")

        assertEquals(listOf("passOn", "passOn"), done)
    }

    private fun frame(): List<Float> {
        pilot.recording.startAgain()
        pilot.drawInk(PIXEL_RATIO)
        return pilot.recording.run { steps.take(size) }
    }

    @Test
    fun shouldTakeTheInkAwayAndRefuseOldClicksWhenTheDisplayChanges() {
        take(event = """{"event":"started"}""")
        take(event = """{"event":"clockShowed","time":100000}""")
        order(LINE)
        val inked = frame()
        take(now = 1_000, """{"event":"display","width":800,"height":600}""")

        assertEquals(1, inked.count { it == Step.LINE.ordinal.toFloat() })
        assertEquals(
            listOf(Step.SAVE, Step.SCALE, Step.RESTORE).map { it.ordinal.toFloat() },
            frame().filter { it != PIXEL_RATIO }
        )
        assertEquals("The display changed, which cleared your ink.", sent.last().text("text"))
        sent.clear()

        orderClick(time = 100_900, now = 1_200)

        assertEquals(listOf("0 stale_input"), results)
    }

    @Test
    fun shouldEndADragWhenTheDisplayChanges() {
        take(event = """{"event":"started"}""")
        order(
            """{"type":"drag"}""",
            """{"type":"sleep","ms":1000}""",
            MOVE,
            """{"type":"release"}"""
        )
        done.clear()

        take(now = 500, """{"event":"display","width":800,"height":600}""")
        take(now = 5_000)

        assertEquals(listOf("releaseAll"), done - setOf("redrawInk", "sendPicture"))
        assertContains(results, "3 stale_context")
    }

    @Test
    fun shouldNotAskAnyMoreWhenTheDisplayChanges() {
        take(event = """{"event":"started"}""")
        answers["showQuestion"] = JsonPrimitive(QuestionView.WHOLE.ordinal)
        order("""{"type":"sleep","ms":2000}""", CONFIRM)

        take(now = 500, """{"event":"display","width":800,"height":600}""")
        take(now = 20_000)

        assertEquals(emptyList(), done.filter { it in setOf("showQuestion", "pressButton") })
    }

    @Test
    fun shouldKeepUpWithADrawingOfManyShortMoves() {
        take(event = """{"event":"started"}""")
        order(MOVE, """{"type":"drag"}""")
        repeat(16) { order("""{"type":"move","x":${150 + 50 * (it % 2)},"y":${50 + 10 * it}}""") }
        order("""{"type":"release"}""")

        for (now in 0L..1_500L step 15) take(now)

        assertEquals(19, results.count { it.endsWith(" succeeded") })
        assertEquals(1, done.count { it == "pressButton" })
        assertEquals("releaseButton", done.last { "Button" in it })
    }
}
