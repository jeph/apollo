package io.jeph.apollo.live

internal interface CallDevices {
    val available: Set<Int>

    fun watch(onChange: () -> Unit)

    fun unwatch()

    fun use(type: Int)

    fun clear()
}

internal class CallRoute(
    private val devices: CallDevices,
    private val typesByPreference: List<Int>
) {
    private var inCall = false

    fun open() {
        inCall = true
        devices.watch(::choose)
    }

    fun close() {
        if (!inCall) return
        inCall = false
        devices.unwatch()
        devices.clear()
    }

    private fun choose() {
        // Android still delivers changes it had queued before unwatch.
        if (!inCall) return
        val available = devices.available
        typesByPreference.find { it in available }?.let(devices::use)
    }
}
