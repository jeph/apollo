package io.jeph.apollo.assistant

import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import androidx.core.net.toUri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.MainActivity
import io.jeph.apollo.assistant.orb.AssistantOrb
import io.jeph.apollo.overlay.ApolloApplication

internal class AssistantHost(private val app: ApolloApplication) {
    private val access = AssistantAccess(app)
    private var channel: MethodChannel? = null
    var openings = AssistantOpenings(::send)
        private set
    var sheet: AssistantSheet? = null
    var prompts: AssistantPrompts? = null
    private val openSheet get() = sheet?.takeIf { openings.open }
    val inApp get() = prompts?.visible == true
    val orb by lazy { AssistantOrb(app.resources) }
    val bubble = AssistantBubble(app) {
        send("dismissed", null)
        app.releaseEngine()
    }

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "apollo/assistant").also {
            it.setMethodCallHandler(::handle)
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        openings = AssistantOpenings(::send)
        bubble.look = null
    }

    fun tapped() {
        if (openings.open) send("tap", null)
    }

    private fun render(look: AssistantLook) {
        orb.mood = look.mood
        openSheet?.orb?.follow(look.orb)
        bubble.look = look
    }

    private fun send(method: String, arguments: Any?) {
        channel?.invokeMethod(method, arguments)
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        when (call.method) {
            "state" -> openings.report { resume ->
                reply.success(if (resume == null) state() else state() + (RESUME to resume))
            }

            "openAssistantSettings" -> openSettings(reply)

            "requestScreenAccess" -> request(access.screenPrompt(), reply)

            "requestMicrophone" -> request(access.microphonePrompt(), reply)

            "openLink" -> openLink((call.arguments as String).toUri(), reply)

            "render" -> {
                render(call.assistantLook())
                reply.success(null)
            }

            "close" -> {
                sheet?.hide()
                reply.success(null)
            }

            "openApp" -> {
                openApp()
                reply.success(null)
            }

            "capture" -> openSheet.capture(access.screen, reply)

            else -> reply.notImplemented()
        }
    }

    private fun openSettings(reply: MethodChannel.Result) {
        try {
            access.openSettings()
            reply.success(state())
        } catch (_: ActivityNotFoundException) {
            reply.unavailable()
        }
    }

    private fun request(prompt: Intent?, reply: MethodChannel.Result) {
        val answer = { available: Boolean ->
            if (available) reply.success(state()) else reply.unavailable()
        }
        val prompts = prompts
        val sheet = openSheet
        when {
            prompt == null -> answer(true)
            prompts != null -> prompts.show(prompt, answer)
            sheet != null -> sheet.prompts.ask(prompt, answer)
            else -> answer(false)
        }
    }

    private fun openLink(uri: Uri, reply: MethodChannel.Result) {
        val sheet = openSheet ?: return reply.unavailable()
        reply.success(sheet.launch(uri))
    }

    private fun openApp() {
        app.startActivity(
            Intent.makeMainActivity(ComponentName(app, MainActivity::class.java))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
    }

    private fun state(): Map<String, Any> = mapOf(
        "supported" to access.supported,
        "selected" to access.selected,
        "screenAccess" to if (access.screen) "granted" else "needed",
        "microphone" to if (access.microphone) "granted" else "needed",
        "open" to openings.open
    )
}

private fun AssistantSheet?.capture(allowed: Boolean, reply: MethodChannel.Result) = when {
    this == null -> reply.failed(CaptureFailure.CLOSED)

    !allowed -> reply.failed(CaptureFailure.DENIED)

    else -> captures.request { image, app ->
        when (image) {
            is Jpeg -> reply.success(mapOf("image" to image.bytes, "app" to app))
            is CaptureFailure -> reply.failed(image)
        }
    }
}

private fun MethodChannel.Result.unavailable() =
    error("unavailable", "Android has no screen for this request", null)

private fun MethodChannel.Result.failed(failure: CaptureFailure) =
    error(failure.name.lowercase(), failure.message, null)
