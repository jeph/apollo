package io.jeph.apollo.pilot

import io.jeph.apollo.control.NamedApp
import io.jeph.apollo.control.SafeLink
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.test.runTest

class PilotToolsTest {
    private data class App(override val id: String, override val isApollo: Boolean = false) :
        NamedApp {
        override val names get() = listOf(id)
    }

    private class Device : PilotDevice<App> {
        val opened = mutableListOf<String>()
        var problem: String? = null

        override suspend fun installed() = listOf(App("Maps"), App("Apollo", isApollo = true))

        override suspend fun open(app: App) = problem.also { opened += app.id }

        override suspend fun open(link: SafeLink): LinkOpening {
            opened += link.uri
            return LinkOpening("Phone", problem)
        }

        override suspend fun read() = ToolAnswer(isDone = true, "x".repeat(20_000))
    }

    private val device = Device()
    private var freedom = Freedom.USE
    private val tools = PilotTools(device) { freedom }

    private suspend fun answers() = listOf(
        tools.use("open_app", "maps"),
        tools.use("open_link", "https://example.com/a"),
        tools.use("open_link", "tel:123")
    )

    @Test
    fun shouldOpenAppsAndLinks() = runTest {
        assertEquals(
            listOf("Maps is opening.", "example.com is opening.", "Phone is opening.")
                .map { ToolAnswer(isDone = true, it) },
            answers()
        )
        assertEquals(listOf("Maps", "https://example.com/a", "tel:123"), device.opened)
    }

    @Test
    fun shouldTellWhatWentWrong() = runTest {
        device.problem = "It is broken."

        assertEquals(List(3) { ToolAnswer(isDone = false, "It is broken.") }, answers())
    }

    @Test
    fun shouldNeitherOpenApolloNorUnsafeLinks() = runTest {
        val answers = listOf(
            tools.use("open_app", "Apollo"),
            tools.use("open_link", "file:///etc/hosts"),
            tools.use("open_app", "Mapz")
        )

        assertEquals(List(3) { false }, answers.map { it.isDone })
        assertEquals("No single app matches \"Mapz\". Close: Maps.", answers.last().text)
        assertEquals(emptyList(), device.opened)
    }

    @Test
    fun shouldOnlyUseWhatTheOpenWindowAllows() = runTest {
        val calls = listOf("open_app" to "Maps", "open_link" to "tel:123", "read_screen" to "")

        val allowed = Freedom.entries.associateWith { now ->
            freedom = now
            calls.filter { (tool, argument) -> tools.use(tool, argument).isDone }.map { it.first }
        }

        assertEquals(
            mapOf(
                Freedom.USE to listOf("open_app", "open_link", "read_screen"),
                Freedom.LEAVE to listOf("open_app", "open_link"),
                Freedom.NOTHING to emptyList()
            ),
            allowed
        )
    }

    @Test
    fun shouldNotReadOutAnEndlessScreen() = runTest {
        assertEquals(12_000, tools.use("read_screen", "").text.length)
    }
}
