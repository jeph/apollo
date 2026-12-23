package io.jeph.apollo.speech

import android.app.Activity
import android.app.Application
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.concurrent.Executor

internal class SpeechHost(application: Application, worker: Executor) {
    var onLevel: ((Float) -> Unit)? = null
    private var channel: MethodChannel? = null
    private val recognition = RecognizerConnection(application)
    private val main = Handler(Looper.getMainLooper())
    private val schedule: Schedule = { delayMs, action -> main.postDelayed(action, delayMs) }
    private val language = RecognitionLanguage(application, recognition, schedule)
    private val download = LanguageDownload(language, schedule)
    private val input = SpeechInput(
        OnDeviceRecognizer(application, recognition, language),
        schedule,
        { onLevel?.invoke(it) },
        ::stopSpeaking,
        ::send
    )
    private val engine = AndroidSpeechEngine(application, worker)
    private val output = SpeechOutput(engine, TextToSpeech.getMaxSpeechInputLength(), ::send)
    private val voiceDownload = VoiceDownload(engine, schedule)

    init {
        application.registerActivityLifecycleCallbacks(ActivityResumed(download::userReturned))
    }

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "apollo/speech").apply {
            setMethodCallHandler(::handle)
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        download.close()
        voiceDownload.close()
        input.close()
        output.close()
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        when (call.method) {
            "status" -> language.status { reply.success(it.wire()) }

            "downloadLanguage" -> download.request { reply.success(it.wire()) }

            "listen" -> reply.thenRun {
                listen(call.required("id"), call.argument("overReply") ?: false)
            }

            "stopListening" -> reply.thenRun(input::stop)

            "finishListening" -> reply.thenRun(input::finish)

            "voices" -> engine.voices(reply::sendVoices)

            "downloadVoice" -> voiceDownload.request(call.required("voice"), reply::sendVoices)

            "speak" -> reply.thenRun {
                output.speak(call.required("id"), call.required("text"), call.argument("voice"))
            }

            "stopSpeaking" -> reply.thenRun(output::stop)

            else -> reply.notImplemented()
        }
    }

    private fun listen(id: Int, overReply: Boolean) {
        val reply = output.reply
        if (overReply && reply == null) {
            input.stop()
        } else {
            input.listen(id, reply.takeIf { overReply })
        }
    }

    private fun stopSpeaking() = output.stop()

    private fun send(event: SpeechEvent) {
        val (method, arguments) = event.wire()
        channel?.invokeMethod(method, arguments)
    }
}

private fun MethodChannel.Result.thenRun(action: () -> Unit) {
    success(null)
    action()
}

private fun MethodChannel.Result.sendVoices(voices: List<SpeechVoice>?) {
    if (voices == null) {
        error("failed", null, null)
    } else {
        success(voices.choices(deviceLanguage()).map { it.wire() })
    }
}

private fun <T> MethodCall.required(name: String): T = requireNotNull(argument<T>(name))

private fun LanguageStatus.wire() = mapOf(
    "recognition" to recognition.name.lowercase(Locale.ROOT),
    "language" to Locale.forLanguageTag(tag).displayName,
    "interrupt" to (recognition == Recognition.READY && canCancelEcho())
)

private fun SpeechVoice.wire() = mapOf(
    "id" to name,
    "accent" to accent,
    "gender" to gender?.name?.lowercase(Locale.ROOT),
    "installed" to installed
)

private fun SpeechEvent.wire(): Pair<String, Map<String, Any>> = when (this) {
    is SpeechEvent.Partial -> "partial" to mapOf("id" to id, "text" to text)

    is SpeechEvent.Heard -> "heard" to mapOf("id" to id, "text" to text)

    is SpeechEvent.ListenFailed ->
        "listenFailed" to mapOf("id" to id, "reason" to reason.name.lowercase(Locale.ROOT))

    is SpeechEvent.Progress -> "progress" to mapOf("id" to id, "start" to start, "end" to end)

    is SpeechEvent.Spoken -> "spoken" to mapOf("id" to id)

    is SpeechEvent.SpeechFailed -> "speechFailed" to mapOf("id" to id)
}

private class ActivityResumed(private val resumed: () -> Unit) :
    Application.ActivityLifecycleCallbacks {
    override fun onActivityResumed(activity: Activity) = resumed()

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit

    override fun onActivityStarted(activity: Activity) = Unit

    override fun onActivityPaused(activity: Activity) = Unit

    override fun onActivityStopped(activity: Activity) = Unit

    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit

    override fun onActivityDestroyed(activity: Activity) = Unit
}
