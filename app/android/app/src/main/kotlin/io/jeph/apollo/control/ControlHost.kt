package io.jeph.apollo.control

import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.annotation.RequiresApi
import androidx.core.net.toUri
import androidx.core.os.bundleOf
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.overlay.ApolloApplication
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope

// Android's settings scroll to this entry and highlight it.
private const val HIGHLIGHTED = ":settings:fragment_args_key"
private const val HIGHLIGHT_ARGUMENTS = ":settings:show_fragment_args"

internal class ControlHost(private val app: ApolloApplication) {
    private class Connection(val service: ApolloAccessibilityService, val control: PhoneControl)

    private val scope: CoroutineScope = MainScope()
    private var channel: MethodChannel? = null
    private var connection: Connection? = null

    @get:RequiresApi(Build.VERSION_CODES.S)
    val overlayBounds get() = connection?.service?.overlayBounds?.invoke()

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "apollo/control").also {
            it.setMethodCallHandler(::handle)
        }
    }

    fun detach() {
        end()
        channel?.setMethodCallHandler(null)
        channel = null
    }

    @RequiresApi(Build.VERSION_CODES.S)
    fun connected(service: ApolloAccessibilityService) {
        connection = Connection(service, service.control(app, scope))
        channel?.invokeMethod("changed", null)
    }

    fun disconnected(service: ApolloAccessibilityService) {
        val lost = connection?.takeIf { it.service === service } ?: return
        lost.control.end(PhoneError.OFF)
        connection = null
        channel?.invokeMethod("changed", null)
    }

    fun end() {
        connection?.control?.finish(PhoneError.CLOSED)
    }

    /** Returns false if the picture has to be taken in a way that hides Apollo. */
    fun takePicture(reply: (ScreenPicture?) -> Unit): Boolean {
        val pictures = connection?.control?.pictures?.takeIf { it.isReady } ?: return false
        pictures.take(reply)
        return true
    }

    fun onPicture(step: PictureStep) {
        connection?.control?.onPicture(step)
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        when (call.method) {
            "state" -> reply.success(
                mapOf(
                    "supported" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S),
                    "enabled" to (connection != null)
                )
            )

            "openAccessibilitySettings" -> open(app.accessibilitySettings(), reply)

            "openAppInfo" -> open(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    "package:${app.packageName}".toUri()
                ),
                reply
            )

            "perform" -> perform(call, reply)

            "describe" -> describe(requireNotNull(call.argument<String>("task")), reply)

            "end" -> {
                connection?.control?.end()
                reply.success(null)
            }

            else -> reply.notImplemented()
        }
    }

    private fun perform(call: MethodCall, reply: MethodChannel.Result) {
        val control = connection?.control
            ?: return reply.send(PhoneOutcome.Refused(PhoneError.OFF))
        val order = try {
            ActionArguments(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()).order()
        } catch (refusal: ActionRefused) {
            return reply.send(PhoneOutcome.Refused(refusal.error, refusal.detail))
        }
        control.perform(order, reply::send)
    }

    private fun describe(task: String, reply: MethodChannel.Result) {
        val control = connection?.control ?: return reply.success(null)
        control.describe(task) { screen -> reply.success(screen?.toMap()) }
    }

    private fun open(settings: Intent, reply: MethodChannel.Result) = try {
        app.startActivity(settings.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        reply.success(null)
    } catch (_: ActivityNotFoundException) {
        reply.error("unavailable", "Android has no such screen", null)
    }
}

private fun Context.accessibilitySettings(): Intent {
    val service = ComponentName(this, ApolloAccessibilityService::class.java).flattenToString()
    return Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
        .putExtra(HIGHLIGHTED, service)
        .putExtra(HIGHLIGHT_ARGUMENTS, bundleOf(HIGHLIGHTED to service))
}
