package io.jeph.apollo.pilot.desktop

import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.drawing.Step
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
private const val MOVE = """{"type":"move","x":100,"y":50}"""
private const val CLICK = """{"type":"click"}"""
private const val LINE = """{"type":"ink","gesture":"stroke","points":[[10,10],[20,20]]}"""
private const val CONFIRM = """{"type":"confirm","at":[100,50],"title":"Send","ms":5000}"""

class DesktopPilotTest {
    private val pilot = DesktopPilot(
        PictureFrame(width = 1_000, height = 500),
        ScreenArea(0, 0, 2_000, 1_000)
    )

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
        if (answer != null) pilot.answer(step.number("step")!!.toLong(), answer)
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
        take(now = 500, """{"event":"userActed"}""")
        take(now = 2_000)

        assertEquals("redrawInk", done.first { "Ink" in it })
        assertContains(done, "releaseAll")
        assertEquals(0, done.count { it == "pressButton" })
        assertContains(sent.last().text("text")!!, "used the mouse or the keyboard")
    }

    @Test
    fun shouldLetGoWhenTheUserTakesOverBetweenTwoOrders() {
        take(event = """{"event":"started"}""")
        listOf("""{"type":"hold","key":"cmd"}""", """{"type":"drag"}""").forEach {
            order(it)
            done.clear()
            take(event = """{"event":"userActed"}""")

            assertEquals(listOf("releaseAll"), done - "redrawInk", it)
            assertContains(sent.last().text("text")!!, "what you held was let go")
        }
        sent.clear()

        take(event = """{"event":"userActed"}""")

        assertEquals(emptyList(), sent)
    }

    @Test
    fun shouldCloseAQuestionThatTheUserNoLongerNeedsToAnswer() {
        take(event = """{"event":"started"}""")
        answers["showQuestion"] = JsonPrimitive(QuestionView.WHOLE.ordinal)
        order(CONFIRM, CLICK)
        assertContains(done, "awaitAnswer")

        take(now = 500, """{"event":"userActed"}""")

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
    fun shouldTakeTheInkAwayWhenTheDisplayChanges() {
        take(event = """{"event":"started"}""")
        order(LINE)
        val inked = frame()
        take(event = """{"event":"display","width":800,"height":600}""")

        assertEquals(1, inked.count { it == Step.LINE.ordinal.toFloat() })
        assertEquals(
            listOf(Step.SAVE, Step.SCALE, Step.RESTORE).map { it.ordinal.toFloat() },
            frame().filter { it != PIXEL_RATIO }
        )
        assertEquals("The display changed, which cleared your ink.", sent.last().text("text"))
    }
}
