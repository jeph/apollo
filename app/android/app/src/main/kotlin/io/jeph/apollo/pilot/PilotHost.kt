package io.jeph.apollo.pilot

import android.app.Activity
import android.content.Intent
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.control.DevicePresence
import io.jeph.apollo.overlay.ApolloApplication
import kotlinx.coroutines.MainScope

internal class PilotHost(private val app: ApolloApplication) : PilotSessionListener {
    private var channel: MethodChannel? = null
    private var opening: MethodChannel.Result? = null
    private var consent: Intent? = null
    private var session: PilotSession? = null
    val isOn get() = session != null
    val isShared get() = session?.isShared == true

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "apollo/pilot").also {
            it.setMethodCallHandler(::handle)
        }
    }

    fun detach() {
        close()
        channel?.setMethodCallHandler(null)
        channel = null
    }

    fun controlLost() {
        if (!isOn) return
        refuse("controlOff")
        ended("controlOff")
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        when (call.method) {
            "open" -> return open(reply)
            "accept" -> session?.accept(call.arguments as String)
            "send" -> session?.send(call.arguments as String)
            "setMuted" -> session?.mute(call.arguments as Boolean)
            "close" -> close()
            else -> return reply.notImplemented()
        }
        reply.success(null)
    }

    private fun open(reply: MethodChannel.Result) {
        val phone = app.control.phone ?: return reply.refuse("controlOff")
        if (isOn) return reply.refuse("unavailable")
        opening = reply
        val surroundings = app.surroundings(phone.tools.ports.presence)
        // Connects while the user reads Android's question.
        val asking = PilotSession(app, phone, surroundings, MainScope(), this)
        session = asking
        val isAsking = app.askForScreen { grant ->
            if (session !== asking) return@askForScreen
            consent = grant
            if (grant == null) {
                tell("refused")
                return@askForScreen close()
            }
            if (!PilotService.start(app)) ended("closed")
        }
        if (!isAsking) close()
    }

    /** Returns whether to keep the service. */
    fun serviceStarted(isInForeground: Boolean): Boolean {
        val grant = consent
        consent = null
        if (grant != null) {
            val isShared = isInForeground && session?.share(grant) == true
            if (isShared) tell("shared") else ended("closed")
        }
        return isOn
    }

    override fun offered(sdp: String, picture: PictureFrame) {
        opening?.success(
            mapOf("sdp" to sdp, "width" to picture.width, "height" to picture.height)
        )
        opening = null
    }

    override fun ended(event: String) {
        // First, so that nothing is touched any more while Dart hears about it.
        close()
        tell(event)
    }

    override fun tell(event: String, argument: Any?) {
        channel?.invokeMethod(event, argument)
    }

    private fun refuse(code: String) {
        opening?.refuse(code)
        opening = null
    }

    private fun close() {
        refuse("unavailable")
        consent = null
        val ended = session ?: return
        session = null
        ended.close()
        PilotService.stop(app)
    }
}

private fun MethodChannel.Result.refuse(code: String) = error(code, null, null)

/** Answers null if the user refuses. Returns false if Apollo isn't open to ask. */
private fun ApolloApplication.askForScreen(onAnswer: (Intent?) -> Unit): Boolean {
    val manager = requireNotNull(getSystemService(MediaProjectionManager::class.java))
    val display = MediaProjectionConfig.createConfigForDefaultDisplay()
    return assistant.ask(manager.createScreenCaptureIntent(display)) { (_, result) ->
        onAnswer(result?.data?.takeIf { result.resultCode == Activity.RESULT_OK })
    }
}

private fun ApolloApplication.surroundings(presence: DevicePresence) = Surroundings(
    freedom = {
        when {
            assistant.shownSheet != null -> Freedom.NOTHING
            presence.isAway -> Freedom.USE
            presence.isInApollo -> Freedom.LEAVE
            else -> Freedom.NOTHING
        }
    },
    sheetLeaves = { val _ = presence.sheetLeaves() },
    leaveApollo = { assistant.prompts?.leaveApp() == true },
    apollo = FloatingWindows(assistant)
)
