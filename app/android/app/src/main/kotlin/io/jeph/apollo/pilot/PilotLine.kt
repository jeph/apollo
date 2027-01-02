package io.jeph.apollo.pilot

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.jeph.apollo.live.LoudnessMeter
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import org.webrtc.AudioSource
import org.webrtc.AudioTrack
import org.webrtc.DataChannel
import org.webrtc.EglBase
import org.webrtc.IceCandidate
import org.webrtc.MediaConstraints
import org.webrtc.MediaStream
import org.webrtc.PeerConnection
import org.webrtc.PeerConnection.PeerConnectionState
import org.webrtc.PeerConnectionFactory
import org.webrtc.RtpParameters
import org.webrtc.RtpReceiver
import org.webrtc.RtpTransceiver.RtpTransceiverDirection
import org.webrtc.RtpTransceiver.RtpTransceiverInit
import org.webrtc.SdpObserver
import org.webrtc.SessionDescription
import org.webrtc.VideoSource
import org.webrtc.audio.JavaAudioDeviceModule

private const val FRAMES_PER_SECOND = 15
private const val BITS_PER_PIXEL = 4
private const val CHUNKS_PER_LEVEL = 5

internal interface PilotLineListener {
    fun offered(sdp: String)

    /** Also when an interrupted connection is back. */
    fun connected()

    fun interrupted()

    fun closed()

    /** WebRTC has shown the clock that it dates pictures with. */
    fun clockShowed()

    fun received(message: String)

    fun heard(level: Float)
}

/**
 * The connection to Skydive: the screen and the microphone go out, orders come in. It connects at
 * once, but Skydive sees and hears nothing before the user has agreed to [share]. Dart has to
 * prepare the WebRTC library first, as doing it again would undo what Live needs.
 */
internal class PilotLine(
    context: Context,
    private val picture: PictureFrame,
    private val listener: PilotLineListener
) {
    private val main = Handler(Looper.getMainLooper())
    private val meter = LoudnessMeter(CHUNKS_PER_LEVEL) { level ->
        onMain { listener.heard(level) }
    }
    private val audioDevice: JavaAudioDeviceModule
    private val factory: PeerConnectionFactory
    private val egl = EglBase.create()
    private val screen: VideoSource

    /** What Skydive sees. */
    val pictures: ScreenShare
    val clock = PictureClock()
    private val clockWatch: ClockWatch
    private val voice: AudioSource
    private val microphone: AudioTrack
    private val connection: PeerConnection
    private val channel: DataChannel
    private var isShared = false
    private var isMuted = false
    private var isClosed = false

    init {
        audioDevice = JavaAudioDeviceModule.builder(context)
            .setSamplesReadyCallback { meter.hear(it.data.samples()) }
            .createAudioDeviceModule()
        factory = PeerConnectionFactory.builder()
            .setAudioDeviceModule(audioDevice)
            .setVideoEncoderFactory(ScreenEncoders(egl.eglBaseContext))
            .createPeerConnectionFactory()
        voice = factory.createAudioSource(MediaConstraints())
        microphone = factory.createAudioTrack("microphone", voice)
        microphone.setEnabled(false)
        screen = factory.createVideoSource(true)
        val configuration = PeerConnection.RTCConfiguration(emptyList())
        configuration.sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN
        configuration.bundlePolicy = PeerConnection.BundlePolicy.MAXBUNDLE
        configuration.continualGatheringPolicy =
            PeerConnection.ContinualGatheringPolicy.GATHER_CONTINUALLY
        connection = requireNotNull(factory.createPeerConnection(configuration, Watcher()))
        clockWatch = ClockWatch(connection, clock, main, listener::clockShowed)
        // Skydive expects them in this order.
        val _ = connection.addTransceiver(microphone, sending(RtpTransceiverDirection.SEND_RECV))
        sendScreen()
        pictures = ScreenShare(context, egl, screen.capturerObserver, ShareWatcher())
        channel = connection.createDataChannel(
            "",
            DataChannel.Init().apply {
                negotiated = true
                id = 0
            }
        )
        channel.registerObserver(ChannelWatcher())
        offer()
    }

    /** Returns false if Android refuses. */
    fun share(consent: Intent): Boolean {
        isShared = pictures.start(consent, picture, FRAMES_PER_SECOND)
        useMicrophone()
        return isShared
    }

    /** Once it is connected and shared, as nothing shows WebRTC's clock before. */
    fun watchClock() = clockWatch.start()

    private fun sendScreen() {
        val sending = connection.addTransceiver(
            factory.createVideoTrack("screen", screen),
            sending(RtpTransceiverDirection.SEND_ONLY)
        ).sender
        sending.parameters = sending.parameters.apply {
            degradationPreference = RtpParameters.DegradationPreference.MAINTAIN_RESOLUTION
            encodings.forEach {
                it.maxBitrateBps = BITS_PER_PIXEL * picture.width * picture.height
                it.maxFramerate = FRAMES_PER_SECOND
            }
        }
    }

    private fun sending(direction: RtpTransceiverDirection) =
        RtpTransceiverInit(direction, listOf("pilot"))

    private fun offer() = connection.createOffer(
        object : DescriptionWatcher() {
            override fun onCreateSuccess(offer: SessionDescription) {
                connection.setLocalDescription(DescriptionWatcher(), offer)
                // Skydive learns the phone's addresses from the connection itself.
                onMain { listener.offered(offer.description) }
            }
        },
        MediaConstraints()
    )

    fun accept(answer: String) = connection.setRemoteDescription(
        DescriptionWatcher(),
        SessionDescription(SessionDescription.Type.ANSWER, answer)
    )

    fun send(message: String) {
        if (isClosed || channel.state() != DataChannel.State.OPEN) return
        channel.send(DataChannel.Buffer(ByteBuffer.wrap(message.toByteArray()), false))
    }

    fun mute(isMuted: Boolean) {
        this.isMuted = isMuted
        useMicrophone()
    }

    private fun useMicrophone() = microphone.setEnabled(isShared && !isMuted)

    fun close() {
        if (isClosed) return
        isClosed = true
        clockWatch.stop()
        channel.unregisterObserver()
        channel.dispose()
        // Its encoder still reads pictures with the thread of the capturer.
        connection.dispose()
        pictures.close()
        screen.dispose()
        voice.dispose()
        factory.dispose()
        audioDevice.release()
        egl.release()
    }

    private fun onMain(tell: () -> Unit) {
        main.post { if (!isClosed) tell() }
    }

    private open inner class DescriptionWatcher : SdpObserver {
        override fun onCreateSuccess(offer: SessionDescription) = Unit

        override fun onSetSuccess() = Unit

        override fun onCreateFailure(error: String?) = onMain(listener::closed)

        override fun onSetFailure(error: String?) = onMain(listener::closed)
    }

    private inner class ShareWatcher : ScreenShare.Listener {
        override fun screenGone() = onMain(listener::closed)
    }

    private inner class ChannelWatcher : DataChannel.Observer {
        override fun onBufferedAmountChange(previous: Long) = Unit

        override fun onStateChange() = onMain {
            when (channel.state()) {
                DataChannel.State.OPEN -> listener.connected()
                DataChannel.State.CLOSED -> listener.closed()
                else -> Unit
            }
        }

        override fun onMessage(buffer: DataChannel.Buffer) {
            val message = Charsets.UTF_8.decode(buffer.data).toString()
            onMain { listener.received(message) }
        }
    }

    private inner class Watcher : ConnectionWatcher() {
        override fun onConnectionChange(state: PeerConnectionState) = onMain {
            when (state) {
                PeerConnectionState.CONNECTED if channel.state() == DataChannel.State.OPEN ->
                    listener.connected()

                PeerConnectionState.DISCONNECTED -> listener.interrupted()

                PeerConnectionState.FAILED, PeerConnectionState.CLOSED -> listener.closed()

                else -> Unit
            }
        }
    }
}

/** Ignores what a call that only sends doesn't need. */
private abstract class ConnectionWatcher : PeerConnection.Observer {
    override fun onIceGatheringChange(state: PeerConnection.IceGatheringState) = Unit

    override fun onSignalingChange(state: PeerConnection.SignalingState) = Unit

    override fun onIceConnectionChange(state: PeerConnection.IceConnectionState) = Unit

    override fun onIceConnectionReceivingChange(isReceiving: Boolean) = Unit

    override fun onIceCandidate(candidate: IceCandidate) = Unit

    override fun onIceCandidatesRemoved(candidates: Array<IceCandidate>) = Unit

    override fun onAddStream(stream: MediaStream) = Unit

    override fun onRemoveStream(stream: MediaStream) = Unit

    override fun onDataChannel(channel: DataChannel) = Unit

    override fun onRenegotiationNeeded() = Unit

    override fun onAddTrack(receiver: RtpReceiver, streams: Array<MediaStream>) = Unit
}

private fun ByteArray.samples(): FloatBuffer {
    val samples = ByteBuffer.wrap(this).order(ByteOrder.nativeOrder()).asShortBuffer()
    return FloatBuffer.wrap(FloatArray(samples.remaining()) { samples.get().toFloat() })
}
