package io.jeph.apollo.pilot

import io.jeph.apollo.control.ControlledApp
import io.jeph.apollo.control.FakeDevice
import io.jeph.apollo.control.InstalledApp
import io.jeph.apollo.control.LinkHandler
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PilotToolsTest {
    private var freedom = Freedom.USE

    private fun TestScope.device() = FakeDevice(this)

    private fun FakeDevice.pilotTools() = PilotTools(tools, hands) { freedom }

    @Test
    fun shouldOpenAppsAndReadTheScreen() = runTest {
        val device = device()
        val tools = device.pilotTools()

        assertTrue(tools.use("open_app", "Maps").isDone)
        assertTrue("Open" in tools.use("read_screen", "").text)
        assertEquals(listOf("launch com.maps"), device.hands.done)
    }

    @Test
    fun shouldNeverOpenApollo() = runTest {
        val device = device()
        val apollo = ControlledApp("io.jeph.apollo", "Apollo")
        device.apps.installed += apollo
        device.apps.linkHandler = LinkHandler.App(InstalledApp(apollo, "io.jeph.apollo.Main"))
        val tools = device.pilotTools()

        assertFalse(tools.use("open_app", "Apollo").isDone)
        assertFalse(tools.use("open_link", "https://example.com").isDone)
        assertEquals(emptyList<String>(), device.hands.done)
    }

    @Test
    fun shouldOnlyOpenAnotherAppWhileApolloIsOpen() = runTest {
        freedom = Freedom.LEAVE
        val device = device()
        val tools = device.pilotTools()

        assertFalse(tools.use("read_screen", "").isDone)
        assertTrue(tools.use("open_app", "Maps").isDone)
    }

    @Test
    fun shouldDoNothingWhileTheSheetOrTheLockScreenIsOpen() = runTest {
        freedom = Freedom.NOTHING
        val device = device()
        val tools = device.pilotTools()

        assertFalse(tools.use("open_app", "Maps").isDone)
        assertEquals(emptyList<String>(), device.hands.done)
    }
}
