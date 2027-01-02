package io.jeph.apollo.assistant

import android.app.KeyguardManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.RectF
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.widget.Toast
import androidx.core.net.toUri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.MainActivity
import io.jeph.apollo.assistant.orb.pip.assistantOrb
import io.jeph.apollo.control.ControlHost
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.openLink

private const val CAPTURE_DEADLINE_MS = 3_000L

internal class AssistantHost(private val app: ApolloApplication) {
    private val access = AssistantAccess(app)
    private var channel: MethodChannel? = null
    var openings = AssistantOpenings(::send, ::chat, ::dismissed)
        private set
    private val chat get() = bubble.chat
    private val dismissed get() = bubble.dismissed
    var sheet: AssistantSheet? = null
    var prompts: AssistantPrompts? = null
    var inAppSheet: InAppSheet? = null
    val openSheet get() = sheet?.takeIf { it.isOpen }

    /** Both need Flutter's only view, so there is never more than one of them. */
    private val anySheet: BubbleSheet? get() = sheet ?: inAppSheet
    val bubbleSheet: BubbleSheet? get() = sheet ?: inAppSheet?.takeIf { it.isInFront }
    val shownSheet get() = bubbleSheet?.takeIf { it.isOpen }
    val inApp get() = prompts?.visible == true
    private val keyguard by lazy {
        requireNotNull(app.getSystemService(KeyguardManager::class.java))
    }
    private val power by lazy { requireNotNull(app.getSystemService(PowerManager::class.java)) }
    private val main = Handler(Looper.getMainLooper())
    val captures = AssistantCaptures<Bitmap> { main.postDelayed(it, CAPTURE_DEADLINE_MS) }
    val floating
        get() = bubble.holdsChat &&
            app.bubbleWindow?.visible != true &&
            power.isInteractive &&
            keyguard.deviceLock.allowsUnattendedLook(inApp)
    private val unlocked
        get() = power.isInteractive &&
            keyguard.deviceLock.gestureTarget(inApp) != GestureTarget.UNLOCK
    val floatingBubbles
        get() = bubble.windows + listOfNotNull(app.overlayPreferences.collapsedBubble)
    val orb by lazy { assistantOrb(app.resources, bubble.hat, bubble.bedtime) }
    val bubble = AssistantBubble(
        app,
        onGesture = { send("gesture", it.wireName) },
        onApproval = { id, choice -> send("approval", mapOf("id" to id, "choice" to choice)) }
    ) {
        send("dismissed", null)
        app.releaseEngine()
    }

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "apollo/assistant").also {
            it.setMethodCallHandler(::handle)
        }
    }

    fun detach() {
        captures.close()
        channel?.setMethodCallHandler(null)
        channel = null
        openings = AssistantOpenings(::send, ::chat, ::dismissed)
        bubble.look = null
    }

    private fun render(look: AssistantLook) {
        val handover = shownSheet?.handover
        openSheet?.window?.matchBars(app, look)
        handover?.seat = look.seat
        val previous = bubble.look
        val callEnded = look.endsCallOf(previous)
        bubble.look = look
        val mood = if (shownSheet == null) bubble.mood else look.mood
        if (orb.mood != mood || previous?.live != look.live) handover?.card?.bubble?.redraw()
        orb.mood = mood
        if (shownSheet != null) bubble.dismissed = false
        // Posted, because Dart still waits for the answer to this look.
        if (callEnded || !bubble.holdsChat) main.post(::afterWork)
    }

    private fun afterWork() {
        bubble.callEnded()
        app.releaseEngine()
    }

    private fun send(method: String, arguments: Any?) {
        channel?.invokeMethod(method, arguments)
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        when (call.method) {
            "state" -> openings.report { missedDismissal, opening ->
                val report = state() + ("dismissed" to missedDismissal)
                reply.success(report + opening.orEmpty())
            }

            "openAssistantSettings" -> openSettings(reply)

            "requestScreenAccess" -> request(access.screenPrompt(), reply) { state() }

            "requestMicrophone", "requestBubble" -> {
                val (prompt, answer) = access.permission(call.method)
                request(prompt, reply, answer)
            }

            "canShowBubble" -> reply.success(access.overlay)

            "openLink" -> openLink((call.arguments as String).toUri(), reply)

            "render" -> {
                render(call.assistantLook(bubble.look))
                reply.success(null)
            }

            "showLoudness", "showMessage", "keepFree" -> {
                follow(call, app)
                reply.success(null)
            }

            "enter", "takeOver", "showFlight", "touchBubble", "giveBack" ->
                shownSheet?.handover?.handle(call, reply) ?: reply.unavailable()

            "close", "dismiss", "openSheet", "openApp", "openAppSettings" -> switch(
                call.method,
                reply
            )

            "capture" -> capture(access.screen, reply, app.control)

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

    fun request(prompt: Intent?, reply: MethodChannel.Result, answer: (PromptEnd) -> Any) {
        if (prompt == null) return reply.success(answer(PromptEnd.CLOSED))
        val isAsking = ask(prompt) { (end) ->
            if (end == PromptEnd.UNAVAILABLE) {
                reply.unavailable()
            } else {
                reply.success(answer(end))
            }
        }
        if (!isAsking) reply.unavailable()
    }

    /** Returns false if Apollo isn't open to ask, and never answers then. */
    fun ask(prompt: Intent, onAnswer: (PromptAnswer) -> Unit): Boolean {
        val prompts = prompts
        val sheet = openSheet
        when {
            prompts != null -> prompts.show(prompt, onAnswer)
            sheet != null -> sheet.prompts.ask(prompt, onAnswer)
            else -> return false
        }
        return true
    }

    private fun switch(to: String, reply: MethodChannel.Result) {
        when (to) {
            "close" -> anySheet?.hide()

            "dismiss" -> anySheet?.hide(keepsBubble = false)

            // Otherwise Android would ask for the PIN when a call ends by itself.
            "openSheet" -> if (unlocked) bubble.openSheet() else return reply.unavailable()

            "openAppSettings" -> {
                access.openAppSettings()
                anySheet?.hide()
            }

            "openApp" -> {
                bubble.pinned = bubble.paired
                if (openings.openInApp) inAppSheet?.hide() else app.openApollo()
            }
        }
        reply.success(null)
    }

    private fun state(): Map<String, Any> = mapOf(
        "selected" to access.selected,
        "screenAccess" to if (access.screen) "granted" else "needed",
        "microphone" to if (access.microphone) "granted" else "needed"
    )
}

private val MethodCall.viewParts
    get() = (arguments as List<*>).map { part ->
        val (left, top, right, bottom) = (part as List<*>).map { (it as Double).toFloat() }
        RectF(left, top, right, bottom)
    }

private fun Context.openApollo() = startActivity(
    Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
)

private fun AssistantHost.openLink(uri: Uri, reply: MethodChannel.Result) {
    val sheet = shownSheet ?: return reply.unavailable()
    val opened = sheet.container.context.openLink(uri)
    if (opened) sheet.hide()
    reply.success(opened)
}

private fun AssistantHost.follow(call: MethodCall, context: Context) = when (call.method) {
    "showMessage" ->
        Toast.makeText(context, call.arguments as String, Toast.LENGTH_LONG).show()

    "keepFree" -> bubble.freeParts = call.viewParts

    else -> hear(call)
}

private fun AssistantHost.hear(call: MethodCall) {
    val user = requireNotNull(call.argument<Double>("user")).toFloat()
    val voice = requireNotNull(call.argument<Double>("voice")).toFloat()
    orb.hear(user, voice) {
        bubble.window?.invalidate()
        shownSheet?.handover?.card?.bubble?.redraw()
    }
}

private fun AssistantHost.capture(
    allowed: Boolean,
    reply: MethodChannel.Result,
    control: ControlHost
) {
    if (openSheet == null && !floating) return reply.failed(CaptureFailure.CLOSED)
    if (!allowed) return reply.failed(CaptureFailure.DENIED)
    val isTaking = control.takePicture { answer(it.image, it.app, reply) }
    if (!isTaking) captureWithoutControl(reply)
}

private fun AssistantHost.captureWithoutControl(reply: MethodChannel.Result) {
    captures.request { image, app -> answer(image, app, reply) }
    if (openSheet == null) bubble.service?.showSession(captureArguments(), 0)
}

private fun AssistantHost.answer(image: CapturedImage, app: String?, reply: MethodChannel.Result) =
    when {
        openSheet == null && !floating -> reply.failed(CaptureFailure.CLOSED)
        image is Jpeg -> reply.success(mapOf("image" to image.bytes, "app" to app))
        else -> reply.failed(image as? CaptureFailure ?: CaptureFailure.FAILED)
    }

private fun MethodChannel.Result.unavailable() =
    error("unavailable", "Android has no screen for this request", null)

private fun MethodChannel.Result.failed(failure: CaptureFailure) =
    error(failure.name.lowercase(), failure.message, null)
