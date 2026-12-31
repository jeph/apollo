package io.jeph.apollo.pilot

import java.nio.ByteBuffer
import org.junit.Assert.assertEquals
import org.junit.Test
import org.webrtc.JavaI420Buffer
import org.webrtc.VideoCodecStatus
import org.webrtc.VideoEncoder
import org.webrtc.VideoFrame

class FallbackTest {
    private val log = mutableListOf<String>()

    private inner class Encoder(
        private val name: String,
        private val starts: VideoCodecStatus = VideoCodecStatus.OK,
        private val encodes: List<VideoCodecStatus> = listOf(VideoCodecStatus.OK)
    ) : VideoEncoder {
        private var count = 0

        override fun initEncode(settings: VideoEncoder.Settings, callback: VideoEncoder.Callback) =
            starts

        override fun release(): VideoCodecStatus {
            log += "release $name"
            return VideoCodecStatus.OK
        }

        override fun encode(frame: VideoFrame, info: VideoEncoder.EncodeInfo): VideoCodecStatus {
            log += name
            return encodes[minOf(count++, encodes.lastIndex)]
        }

        override fun setRateAllocation(allocation: VideoEncoder.BitrateAllocation, framerate: Int) =
            VideoCodecStatus.OK

        override fun getScalingSettings(): VideoEncoder.ScalingSettings =
            VideoEncoder.ScalingSettings.OFF

        override fun getImplementationName() = name
    }

    private fun VideoEncoder.start() = initEncode(
        VideoEncoder.Settings(
            1,
            720,
            1_600,
            1_000,
            15,
            1,
            false,
            VideoEncoder.Capabilities(false)
        )
    ) { _, _ -> }

    private fun VideoEncoder.encode(): VideoCodecStatus {
        val empty = ByteBuffer.allocateDirect(4)
        val picture = JavaI420Buffer.wrap(2, 2, empty, 2, empty, 1, empty, 1, null)
        return encode(VideoFrame(picture, 0, 0), VideoEncoder.EncodeInfo(emptyArray()))
    }

    @Test
    fun shouldUseTheFirstEncoderThatStarts() {
        val encoder = FallbackEncoder(
            listOf(
                { null },
                { Encoder("broken chip", starts = VideoCodecStatus.FALLBACK_SOFTWARE) },
                { Encoder("software") }
            )
        )

        assertEquals(VideoCodecStatus.OK, encoder.start())
        assertEquals(VideoCodecStatus.OK, encoder.encode())
        assertEquals(listOf("release broken chip", "software"), log)
    }

    @Test
    fun shouldGoOnWithTheNextEncoderWhenOneFailsMidway() {
        val chip =
            Encoder("chip", encodes = listOf(VideoCodecStatus.OK, VideoCodecStatus.ERROR))
        val encoder = FallbackEncoder(listOf({ chip }, { Encoder("software") }))
        encoder.start()

        val statuses = List(3) { encoder.encode() }

        assertEquals(List(3) { VideoCodecStatus.OK }, statuses)
        assertEquals(listOf("chip", "chip", "release chip", "software", "software"), log)
    }

    @Test
    fun shouldKeepAnEncoderThatOnlySkipsAPicture() {
        val chip = Encoder("chip", encodes = listOf(VideoCodecStatus.NO_OUTPUT))
        val encoder = FallbackEncoder(listOf({ chip }, { Encoder("software") }))
        encoder.start()

        encoder.encode()
        encoder.encode()

        assertEquals(listOf("chip", "chip"), log)
    }

    @Test
    fun shouldReportWhenNoEncoderIsLeft() {
        val chip = Encoder("chip", encodes = listOf(VideoCodecStatus.ERROR))
        val encoder = FallbackEncoder(listOf { chip })
        encoder.start()

        assertEquals(VideoCodecStatus.ERROR, encoder.encode())
        assertEquals(VideoCodecStatus.UNINITIALIZED, encoder.encode())
    }

    private inner class Painter(private val name: String, private val fails: Boolean = false) :
        ScreenPainter {
        override fun paint(
            screen: VideoFrame.TextureBuffer,
            covers: List<Cover>
        ): VideoFrame.Buffer {
            log += name
            check(!fails)
            return screen
        }

        override fun close() {
            log += "close $name"
        }
    }

    private object Screen : VideoFrame.TextureBuffer {
        override fun getType() = VideoFrame.TextureBuffer.Type.OES

        override fun getTextureId() = 1

        override fun getTransformMatrix() = error("Not painted for real")

        override fun getWidth() = 720

        override fun getHeight() = 1_600

        override fun toI420() = null

        override fun retain() = Unit

        override fun release() = Unit

        override fun cropAndScale(
            left: Int,
            top: Int,
            width: Int,
            height: Int,
            toWidth: Int,
            toHeight: Int
        ) = this
    }

    @Test
    fun shouldStayWithTheProcessorOnceTheGraphicsChipFails() {
        val problems = mutableListOf<Throwable>()
        val painter = FallbackPainter(
            Painter("graphics", fails = true),
            Painter("processor"),
            problems::add
        )

        val pictures = List(2) { painter.paint(Screen, emptyList()) }
        painter.close()

        assertEquals(List(2) { Screen }, pictures)
        assertEquals(1, problems.size)
        assertEquals(
            listOf("graphics", "processor", "processor", "close graphics", "close processor"),
            log
        )
    }
}
