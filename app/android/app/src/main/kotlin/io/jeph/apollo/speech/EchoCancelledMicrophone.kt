package io.jeph.apollo.speech

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.os.Build
import android.os.ParcelFileDescriptor
import android.speech.RecognizerIntent
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import androidx.annotation.RequiresApi
import kotlin.concurrent.thread

private const val SAMPLE_RATE = 16_000
private const val CHUNK_BYTES = SAMPLE_RATE / 25 * Short.SIZE_BYTES
private const val BUFFERED_CHUNKS = 10

internal fun canCancelEcho(): Boolean =
    Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && AcousticEchoCanceler.isAvailable()

/** The recognizer sees the end of its audio when recording ends, for any reason. */
@RequiresApi(Build.VERSION_CODES.TIRAMISU)
internal class EchoCancelledMicrophone(private val context: Context) {
    private val source: ParcelFileDescriptor
    private val sink: ParcelFileDescriptor

    @Volatile private var closed = false

    init {
        val (source, sink) = ParcelFileDescriptor.createPipe()
        this.source = source
        this.sink = sink
        Os.fcntlInt(sink.fileDescriptor, OsConstants.F_SETFL, OsConstants.O_NONBLOCK)
        thread(name = "echo-cancelled-microphone") { sink.use { record() } }
    }

    fun addTo(intent: Intent): Intent = intent
        .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, source)
        .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
        .putExtra(
            RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING,
            AudioFormat.ENCODING_PCM_16BIT
        )
        .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, SAMPLE_RATE)
        .putExtra(
            RecognizerIntent.EXTRA_SEGMENTED_SESSION,
            RecognizerIntent.EXTRA_AUDIO_SOURCE
        )

    // SpeechRecognizer queues its start on the main thread. Android 13 and 14 crash if the pipe is
    // already closed when that start runs, so closing it queues behind.
    fun close() {
        closed = true
        context.mainExecutor.execute(source::close)
    }

    private fun record() {
        val microphone = microphone() ?: return
        val echoCanceler = AcousticEchoCanceler.create(microphone.audioSessionId)
        try {
            if (echoCanceler != null && microphone.state == AudioRecord.STATE_INITIALIZED) {
                echoCanceler.enabled = true
                microphone.startRecording()
                forward(microphone)
            }
        } finally {
            echoCanceler?.release()
            microphone.release()
        }
    }

    private fun microphone(): AudioRecord? {
        val permission = context.checkSelfPermission(Manifest.permission.RECORD_AUDIO)
        if (permission != PackageManager.PERMISSION_GRANTED) return null
        return AudioRecord(
            MediaRecorder.AudioSource.VOICE_COMMUNICATION,
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            CHUNK_BYTES * BUFFERED_CHUNKS
        )
    }

    private fun forward(microphone: AudioRecord) {
        val chunk = ByteArray(CHUNK_BYTES)
        var working = true
        while (working && !closed) {
            val length = microphone.read(chunk, 0, chunk.size)
            working = length > 0 && send(chunk, length)
        }
    }

    // A recognizer that stops reading must not keep this thread, and so the microphone, waiting.
    private fun send(chunk: ByteArray, length: Int): Boolean = try {
        Os.write(sink.fileDescriptor, chunk, 0, length)
        true
    } catch (error: ErrnoException) {
        error.errno == OsConstants.EAGAIN
    }
}
