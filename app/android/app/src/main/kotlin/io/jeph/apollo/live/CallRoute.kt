package io.jeph.apollo.live

internal interface CallDevices {
    val available: Set<Int>

    fun watch(onChange: () -> Unit)

    fun unwatch()

    fun use(type: Int)

    fun clear()
}

/** Devices of [typesOnlyForCalls] make the sound of other apps worse. */
internal class CallRoute(
    private val devices: CallDevices,
    private val typesByPreference: List<Int>,
    private val typesOnlyForCalls: Set<Int>
) {
    private var inCall = false
    private var isPaused = false

    fun open() = start(paused = false)

    /** The paused call is silent but still plays, and would do so on the earpiece. */
    fun pause() = start(paused = true)

    fun close() {
        if (!inCall) return
        inCall = false
        devices.unwatch()
        devices.clear()
    }

    private fun start(paused: Boolean) {
        inCall = true
        isPaused = paused
        choose()
        devices.watch(::choose)
    }

    private fun choose() {
        // Android still delivers changes it had queued before unwatch.
        if (!inCall) return
        val available = devices.available
        val type = typesByPreference.find { it in available } ?: return
        if (isPaused && type in typesOnlyForCalls) devices.clear() else devices.use(type)
    }
}
