package io.jeph.apollo.pilot

import android.app.Activity
import android.content.Intent
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.boundsOnScreen
import kotlinx.coroutines.MainScope

private const val TAG = "PilotHost"

internal class PilotHost(private val app: ApolloApplication) : PilotSessionListener {
    private var channel: MethodChannel? = null
    private var opening: MethodChannel.Result? = null
    private var consent: Intent? = null
    private var session: PilotSession? = null
    val isOn get() = session != null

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

    /** Android or Mobile control ended it. */
    fun end() {
        if (session != null || opening != null) ended("closed")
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
        if (app.control.phone == null) return reply.refuse("controlOff")
        if (opening != null || isOn) return reply.refuse("unavailable")
        opening = reply
        val isAsking = app.askForScreen { grant ->
            if (opening !== reply) return@askForScreen
            consent = grant
            when {
                grant == null -> refuse("screenRefused")
                !PilotService.start(app) -> refuse("unavailable")
            }
        }
        if (!isAsking) refuse("unavailable")
    }

    /** Returns whether to keep the service. */
    fun serviceStarted(isInForeground: Boolean): Boolean {
        val grant = consent
        consent = null
        if (grant != null) {
            session = if (isInForeground) app.startPilot(grant, this) else null
            if (!isOn) refuse("unavailable")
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

/** Returns null if Android or Mobile control doesn't allow it any more. */
private fun ApolloApplication.startPilot(
    grant: Intent,
    listener: PilotSessionListener
): PilotSession? {
    val phone = control.phone ?: return null
    return try {
        PilotSession(this, grant, phone, surroundings(), MainScope(), listener)
    } catch (error: SecurityException) {
        Log.w(TAG, "Android doesn't share the screen", error)
        null
    }
}

private fun ApolloApplication.surroundings() = Surroundings(
    mayAct = {
        assistant.openSheet == null && control.phone?.tools?.ports?.presence?.isAway == true
    },
    apollo = ApolloWindows(
        bubbles = { assistant.floatingBubbles.map { it.boundsOnScreen } },
        isSheetOpen = { assistant.openSheet != null },
        magic = BubbleMagic(assistant.bubble) { assistant.orb }
    )
)
