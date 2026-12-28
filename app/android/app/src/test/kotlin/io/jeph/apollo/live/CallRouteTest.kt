package io.jeph.apollo.live

import android.media.AudioDeviceInfo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CallRouteTest {
    private val devices = FakeDevices()
    private val route = CallRoute(
        devices,
        listOf(AudioDeviceInfo.TYPE_BLUETOOTH_SCO, AudioDeviceInfo.TYPE_BUILTIN_SPEAKER),
        setOf(AudioDeviceInfo.TYPE_BLUETOOTH_SCO)
    )

    @Test
    fun shouldUseTheSpeakerInsteadOfTheEarpieceFromTheStart() {
        route.open()

        assertEquals(AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, devices.used)
    }

    @Test
    fun shouldFollowAHeadsetThatComesAndGoes() {
        route.open()
        devices.available += AudioDeviceInfo.TYPE_BLUETOOTH_SCO
        devices.onChange()
        assertEquals(AudioDeviceInfo.TYPE_BLUETOOTH_SCO, devices.used)

        devices.available -= AudioDeviceInfo.TYPE_BLUETOOTH_SCO
        devices.onChange()
        assertEquals(AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, devices.used)
    }

    @Test
    fun shouldKeepAPausedCallOnTheSpeaker() {
        route.open()
        route.pause()

        assertEquals(AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, devices.used)
    }

    @Test
    fun shouldLeaveAHeadsetInFullQualityWhileAnotherAppPlaysSound() {
        devices.available += AudioDeviceInfo.TYPE_BLUETOOTH_SCO
        route.open()
        route.pause()
        assertNull(devices.used)

        devices.available -= AudioDeviceInfo.TYPE_BLUETOOTH_SCO
        devices.onChange()
        assertEquals(AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, devices.used)
    }

    @Test
    fun shouldTakeTheHeadsetForTheCallAgainAfterwards() {
        devices.available += AudioDeviceInfo.TYPE_BLUETOOTH_SCO
        route.pause()
        route.open()

        assertEquals(AudioDeviceInfo.TYPE_BLUETOOTH_SCO, devices.used)
    }

    @Test
    fun shouldIgnoreADeviceChangeThatWasQueuedBeforeTheCallClosed() {
        route.open()
        route.close()
        devices.onChange()

        assertNull(devices.used)
    }
}

private class FakeDevices : CallDevices {
    override var available =
        setOf(AudioDeviceInfo.TYPE_BUILTIN_EARPIECE, AudioDeviceInfo.TYPE_BUILTIN_SPEAKER)
    var used: Int? = null
    lateinit var onChange: () -> Unit

    override fun watch(onChange: () -> Unit) {
        this.onChange = onChange
    }

    override fun unwatch() = Unit

    override fun use(type: Int) {
        used = type
    }

    override fun clear() {
        used = null
    }
}
