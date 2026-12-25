package io.jeph.apollo.voice

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executor

private const val OUTPUT_TIMEOUT_US = 10_000L
private const val MAX_FRAMES = 800

internal class VoiceWaveformHost(private val worker: Executor) {
    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, "apollo/voice-waveform").setMethodCallHandler { call, reply ->
            worker.execute { read(call, reply) }
        }
    }
}

private fun read(call: MethodCall, reply: MethodChannel.Result) {
    val path = requireNotNull(call.argument<String>("path"))
    val bars = requireNotNull(call.argument<Int>("bars"))
    val levels = try {
        voiceLevels(path, bars)
    } catch (_: IOException) {
        null
    } catch (_: IllegalArgumentException) {
        null
    } catch (_: IllegalStateException) {
        null
    }
    reply.success(levels ?: DoubleArray(0))
}

private fun voiceLevels(path: String, bars: Int): DoubleArray {
    val extractor = MediaExtractor()
    try {
        extractor.setDataSource(path)
        val track = requireNotNull(
            (0 until extractor.trackCount).find { extractor.mimeType(it).startsWith("audio/") }
        )
        extractor.selectTrack(track)
        val format = extractor.getTrackFormat(track)
        require(format.containsKey(MediaFormat.KEY_DURATION))
        val durationUs = format.getLong(MediaFormat.KEY_DURATION)
        val levels = VoiceLevels(bars, durationUs)
        val decoder = MediaCodec.createDecoderByType(extractor.mimeType(track))
        try {
            decoder.configure(format, null, null, 0)
            decoder.start()
            decoder.decode(extractor, durationUs / MAX_FRAMES) { positionUs, pcm ->
                levels.add(positionUs, pcm.order(ByteOrder.nativeOrder()).asShortBuffer())
            }
        } finally {
            decoder.release()
        }
        return levels.toDoubleArray()
    } finally {
        extractor.release()
    }
}

private fun MediaExtractor.mimeType(track: Int) =
    getTrackFormat(track).getString(MediaFormat.KEY_MIME).orEmpty()

private fun MediaCodec.decode(
    extractor: MediaExtractor,
    intervalUs: Long,
    onPcm: (Long, ByteBuffer) -> Unit
) {
    val info = MediaCodec.BufferInfo()
    var isFed = false
    do {
        if (!isFed) isFed = feed(extractor, intervalUs)
        val index = dequeueOutputBuffer(info, OUTPUT_TIMEOUT_US)
        if (index < 0) continue
        if (info.size > 0) onPcm(info.presentationTimeUs, requireNotNull(getOutputBuffer(index)))
        releaseOutputBuffer(index, false)
    } while (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM == 0)
}

private fun MediaCodec.feed(extractor: MediaExtractor, intervalUs: Long): Boolean {
    while (true) {
        val index = dequeueInputBuffer(0)
        if (index < 0) return false
        val size = extractor.readSampleData(requireNotNull(getInputBuffer(index)), 0)
        if (size < 0) {
            queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            return true
        }
        queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
        extractor.skip(intervalUs)
    }
}

private fun MediaExtractor.skip(intervalUs: Long) {
    val nextUs = sampleTime + intervalUs
    while (advance() && sampleTime < nextUs) continue
}
