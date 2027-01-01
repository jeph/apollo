package io.jeph.apollo.pilot

/**
 * Tells when a picture was taken by the clock that the phone itself acts by. WebRTC dates pictures
 * with a clock that it sets once per process and that stands still while the phone sleeps, so it
 * can be hours behind. Main thread only.
 */
internal class PictureClock {
    private var ahead: Long? = null

    /** WebRTC's clock showed [time] at [uptime] or shortly before, as it takes time to hear of it. */
    fun showed(time: Long, uptime: Long): Long {
        val atLeast = time - uptime
        return maxOf(atLeast, ahead ?: atLeast).also { ahead = it }
    }

    /** When the picture of [time] was taken, which was known at [uptime]. */
    fun uptimeOf(time: Long, uptime: Long): Long = time - showed(time, uptime)
}
