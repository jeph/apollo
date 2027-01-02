package io.jeph.apollo.pilot

import android.os.Handler
import android.os.SystemClock
import org.webrtc.PeerConnection
import org.webrtc.RTCStatsReport

/** The other side reports about once a second. Hearing of a few of them soon is precise enough. */
private const val LOOKS = 200
private const val LOOK_AGAIN_MS = 50L
private const val US_PER_MS = 1_000

/** WebRTC only shows its clock by dating the reports that it gets from the other side. */
private const val DATED_BY_WEBRTC = "remote-inbound-rtp"

/** Sets the [clock] when a call begins. Runs on the [main] thread. */
internal class ClockWatch(
    private val connection: PeerConnection,
    private val clock: PictureClock,
    private val main: Handler,
    private val onShown: () -> Unit
) {
    private val look = Runnable { connection.getStats(::looked) }
    private var looksLeft = LOOKS

    fun start() {
        main.post(look)
    }

    /** Before the connection is gone. */
    fun stop() {
        looksLeft = 0
        main.removeCallbacks(look)
    }

    private fun looked(report: RTCStatsReport) {
        val uptime = SystemClock.uptimeMillis()
        val dates = report.statsMap.values.filter { it.type == DATED_BY_WEBRTC }
            .map { (it.timestampUs / US_PER_MS).toLong() }
        main.post {
            if (looksLeft == 0) return@post
            dates.forEach { clock.showed(it, uptime) }
            if (dates.isNotEmpty()) onShown()
            if (--looksLeft > 0) main.postDelayed(look, LOOK_AGAIN_MS)
        }
    }
}
