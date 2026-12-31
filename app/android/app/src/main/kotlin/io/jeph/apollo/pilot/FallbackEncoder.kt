package io.jeph.apollo.pilot

import org.webrtc.VideoCodecStatus
import org.webrtc.VideoEncoder
import org.webrtc.VideoFrame

private val FAILURES = setOf(
    VideoCodecStatus.ERROR,
    VideoCodecStatus.FALLBACK_SOFTWARE,
    VideoCodecStatus.UNINITIALIZED
)

/** Uses the first of the [encoders] that works, and the next one from when it fails. */
internal class FallbackEncoder(private val encoders: List<() -> VideoEncoder?>) : VideoEncoder {
    private class Start(val settings: VideoEncoder.Settings, val callback: VideoEncoder.Callback)

    private var choice = 0
    private var current: VideoEncoder? = null
    private var start: Start? = null
    private var rates: VideoEncoder.RateControlParameters? = null

    override fun initEncode(
        settings: VideoEncoder.Settings,
        callback: VideoEncoder.Callback
    ): VideoCodecStatus {
        val start = Start(settings, callback).also { start = it }
        while (choice < encoders.size && current == null) {
            current = encoders[choice]()?.started(start)
            if (current == null) choice++
        }
        rates?.let { current?.setRates(it) }
        return if (current == null) VideoCodecStatus.ERROR else VideoCodecStatus.OK
    }

    private fun VideoEncoder.started(start: Start): VideoEncoder? {
        if (initEncode(start.settings, start.callback) == VideoCodecStatus.OK) return this
        release()
        return null
    }

    override fun encode(frame: VideoFrame, info: VideoEncoder.EncodeInfo): VideoCodecStatus {
        val status = current?.encode(frame, info) ?: VideoCodecStatus.UNINITIALIZED
        val start = start.takeIf { current != null && status in FAILURES } ?: return status
        release()
        choice++
        initEncode(start.settings, start.callback)
        // A new encoder begins with a complete picture anyway.
        return current?.encode(frame, info) ?: status
    }

    override fun setRateAllocation(
        allocation: VideoEncoder.BitrateAllocation,
        framerate: Int
    ): VideoCodecStatus =
        current?.setRateAllocation(allocation, framerate) ?: VideoCodecStatus.UNINITIALIZED

    override fun setRates(wanted: VideoEncoder.RateControlParameters): VideoCodecStatus {
        rates = wanted
        return current?.setRates(wanted) ?: VideoCodecStatus.UNINITIALIZED
    }

    override fun release(): VideoCodecStatus {
        val status = current?.release()
        current = null
        return status ?: VideoCodecStatus.OK
    }

    override fun getScalingSettings(): VideoEncoder.ScalingSettings =
        VideoEncoder.ScalingSettings.OFF

    override fun getImplementationName() = current?.implementationName ?: "Apollo H.264"
}
