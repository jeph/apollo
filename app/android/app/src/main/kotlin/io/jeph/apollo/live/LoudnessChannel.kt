package io.jeph.apollo.live

import android.os.Handler
import android.os.Looper
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.audio.AudioProcessingAdapter
import com.cloudwebrtc.webrtc.audio.AudioProcessingController
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Tells Dart how loud one side of a call is. */
internal class LoudnessChannel(
    private val name: String,
    private val chunksPerLevel: Int,
    private val sound: (AudioProcessingController) -> AudioProcessingAdapter
) : EventChannel.StreamHandler {
    private val main = Handler(Looper.getMainLooper())
    private var channel: EventChannel? = null
    private var webRtc: FlutterWebRTCPlugin? = null
    private var stopListening: (() -> Unit)? = null

    fun attach(engine: FlutterEngine) {
        webRtc = engine.plugins.get(FlutterWebRTCPlugin::class.java) as FlutterWebRTCPlugin
        channel = EventChannel(engine.dartExecutor.binaryMessenger, name).also {
            it.setStreamHandler(this)
        }
    }

    fun detach() {
        channel?.setStreamHandler(null)
        channel = null
        webRtc = null
        stop()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        val adapter = sound(requireNotNull(webRtc).audioProcessingController)
        val listener = SoundListener(
            LoudnessMeter(chunksPerLevel) { level -> main.post { events.success(level) } }
        )
        adapter.addProcessor(listener)
        stopListening = { adapter.removeProcessor(listener) }
    }

    override fun onCancel(arguments: Any?) = stop()

    private fun stop() {
        stopListening?.invoke()
        stopListening = null
    }
}

private class SoundListener(private val meter: LoudnessMeter) :
    AudioProcessingAdapter.ExternalAudioFrameProcessing {
    override fun initialize(sampleRateHz: Int, numChannels: Int) = Unit

    override fun reset(newRate: Int) = Unit

    override fun process(numBands: Int, numFrames: Int, buffer: ByteBuffer) =
        meter.hear(buffer.order(ByteOrder.nativeOrder()).asFloatBuffer())
}
