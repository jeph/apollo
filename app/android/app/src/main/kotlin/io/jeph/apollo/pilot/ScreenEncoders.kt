package io.jeph.apollo.pilot

import android.media.MediaCodec
import android.media.MediaCodecInfo.CodecCapabilities
import android.media.MediaCodecInfo.CodecProfileLevel
import android.media.MediaCodecInfo.EncoderCapabilities
import android.media.MediaFormat
import android.os.Bundle
import android.util.Log
import java.io.IOException
import java.nio.ByteBuffer
import org.webrtc.EglBase
import org.webrtc.EncodedImage
import org.webrtc.HardwareVideoEncoderFactory
import org.webrtc.VideoCodecInfo
import org.webrtc.VideoCodecStatus
import org.webrtc.VideoEncoder
import org.webrtc.VideoEncoderFactory
import org.webrtc.VideoFrame

private const val TAG = "ScreenEncoders"
private const val H264 = "H264"
private const val KEY_FRAME_SECONDS = 2
private const val WAIT_US = 20_000L
private const val TRIES = 5
private const val NS_PER_US = 1_000L
private const val BITS_PER_KBIT = 1_000
private val BASELINE = mapOf(
    "profile-level-id" to "42e01f",
    "level-asymmetry-allowed" to "1",
    "packetization-mode" to "1"
)

/**
 * Skydive only takes H.264, which WebRTC leaves to the device. The video chip ideally reads the
 * pictures straight from graphics memory. Without such a chip, as in emulators, software does it.
 */
internal class ScreenEncoders(graphics: EglBase.Context) : VideoEncoderFactory {
    private val fromGraphics = HardwareVideoEncoderFactory(graphics, false, false)
    private val fromMemory = HardwareVideoEncoderFactory(null, false, false)
    private val offered = fromMemory.supportedCodecs.filter { it.name == H264 }
        .ifEmpty { listOf(VideoCodecInfo(H264, BASELINE, emptyList())) }

    override fun getSupportedCodecs(): Array<VideoCodecInfo> = offered.toTypedArray()

    override fun createEncoder(info: VideoCodecInfo): VideoEncoder? {
        if (info.name != H264) return null
        return FallbackEncoder(
            listOf(
                { fromGraphics.createEncoder(info) },
                { fromMemory.createEncoder(info) },
                ::SoftwareEncoder
            )
        )
    }
}

private class SoftwareEncoder : VideoEncoder {
    private val info = MediaCodec.BufferInfo()

    /** Whoever joins late needs these before a key frame. Not every codec repeats them itself. */
    private var parameterSets = ByteArray(0)
    private var codec: MediaCodec? = null
    private var callback: VideoEncoder.Callback? = null
    private var width = 0
    private var height = 0

    override fun initEncode(
        settings: VideoEncoder.Settings,
        callback: VideoEncoder.Callback
    ): VideoCodecStatus {
        this.callback = callback
        width = settings.width
        height = settings.height
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height)
        format.setInteger(
            MediaFormat.KEY_COLOR_FORMAT,
            CodecCapabilities.COLOR_FormatYUV420Flexible
        )
        format.setInteger(MediaFormat.KEY_BIT_RATE, settings.startBitrate * BITS_PER_KBIT)
        format.setInteger(MediaFormat.KEY_FRAME_RATE, settings.maxFramerate)
        format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, KEY_FRAME_SECONDS)
        format.setInteger(MediaFormat.KEY_BITRATE_MODE, EncoderCapabilities.BITRATE_MODE_CBR)
        format.setInteger(MediaFormat.KEY_PROFILE, CodecProfileLevel.AVCProfileBaseline)
        format.setInteger(MediaFormat.KEY_LEVEL, CodecProfileLevel.AVCLevel4)
        return try {
            codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC).apply {
                configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                start()
            }
            VideoCodecStatus.OK
        } catch (error: IOException) {
            failed(error)
        } catch (error: IllegalArgumentException) {
            failed(error)
        } catch (error: IllegalStateException) {
            failed(error)
        }
    }

    override fun release(): VideoCodecStatus {
        codec?.release()
        codec = null
        callback = null
        return VideoCodecStatus.OK
    }

    override fun encode(frame: VideoFrame, wanted: VideoEncoder.EncodeInfo): VideoCodecStatus {
        val codec = codec ?: return VideoCodecStatus.UNINITIALIZED
        return try {
            if (EncodedImage.FrameType.VideoFrameKey in wanted.frameTypes) {
                codec.set(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0)
            }
            if (codec.takes(frame)) codec.deliver(frame) else VideoCodecStatus.NO_OUTPUT
        } catch (error: IllegalStateException) {
            failed(error)
        }
    }

    override fun setRateAllocation(
        allocation: VideoEncoder.BitrateAllocation,
        framerate: Int
    ): VideoCodecStatus {
        codec?.set(MediaCodec.PARAMETER_KEY_VIDEO_BITRATE, allocation.sum)
        return VideoCodecStatus.OK
    }

    override fun getScalingSettings(): VideoEncoder.ScalingSettings =
        VideoEncoder.ScalingSettings.OFF

    override fun getImplementationName() = "Apollo software H.264"

    private fun MediaCodec.set(name: String, value: Int) =
        setParameters(Bundle().apply { putInt(name, value) })

    private fun MediaCodec.takes(frame: VideoFrame): Boolean {
        val index = dequeueInputBuffer(WAIT_US)
        val image = if (index < 0) null else getInputImage(index)
        val picture = if (image == null) null else frame.buffer.toI420()
        if (image == null || picture == null) return false
        val halfWidth = (width + 1) / 2
        val halfHeight = (height + 1) / 2
        val planes = image.planes
        copy(Plane(picture.dataY, picture.strideY), planes[0].target(), width, height)
        copy(Plane(picture.dataU, picture.strideU), planes[1].target(), halfWidth, halfHeight)
        copy(Plane(picture.dataV, picture.strideV), planes[2].target(), halfWidth, halfHeight)
        picture.release()
        val size = width * height + 2 * halfWidth * halfHeight
        queueInputBuffer(index, 0, size, frame.timestampNs / NS_PER_US, 0)
        return true
    }

    private fun MediaCodec.deliver(frame: VideoFrame): VideoCodecStatus {
        repeat(TRIES) {
            val index = dequeueOutputBuffer(info, WAIT_US)
            if (index < 0) return@repeat
            val isSetup = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
            val output = requireNotNull(getOutputBuffer(index))
            output.position(info.offset)
            output.limit(info.offset + info.size)
            if (isSetup) {
                parameterSets = ByteArray(info.size).also(output::get)
            } else {
                hand(output, frame)
            }
            releaseOutputBuffer(index, false)
            if (!isSetup) return VideoCodecStatus.OK
        }
        return VideoCodecStatus.NO_OUTPUT
    }

    private fun hand(output: ByteBuffer, frame: VideoFrame) {
        val isKey = info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0
        val copy = ByteBuffer.allocateDirect(parameterSets.size + info.size)
        if (isKey) copy.put(parameterSets)
        copy.put(output).flip()
        val type = if (isKey) {
            EncodedImage.FrameType.VideoFrameKey
        } else {
            EncodedImage.FrameType.VideoFrameDelta
        }
        val image = EncodedImage.builder()
            .setBuffer(copy, null)
            .setEncodedWidth(width)
            .setEncodedHeight(height)
            .setCaptureTimeNs(frame.timestampNs)
            .setFrameType(type)
            .setRotation(frame.rotation)
            .createEncodedImage()
        callback?.onEncodedFrame(image, VideoEncoder.CodecSpecificInfoH264())
        image.release()
    }

    private fun failed(error: Exception): VideoCodecStatus {
        Log.w(TAG, "The screen can't be encoded", error)
        return VideoCodecStatus.ERROR
    }
}

private class Plane(val bytes: ByteBuffer, val rowStride: Int, val pixelStride: Int = 1)

private fun android.media.Image.Plane.target() = Plane(buffer, rowStride, pixelStride)

private fun copy(from: Plane, to: Plane, width: Int, height: Int) {
    val row = ByteArray(width)
    for (y in 0 until height) {
        from.bytes.position(y * from.rowStride)
        from.bytes.get(row)
        if (to.pixelStride == 1) {
            to.bytes.position(y * to.rowStride)
            to.bytes.put(row)
        } else {
            for (x in 0 until width) to.bytes.put(y * to.rowStride + x * to.pixelStride, row[x])
        }
    }
}
