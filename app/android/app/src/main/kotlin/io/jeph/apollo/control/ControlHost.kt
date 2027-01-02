package io.jeph.apollo.control

import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.provider.Settings
import androidx.core.os.bundleOf
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.packageSettings
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope

// Android's settings scroll to this entry and highlight it.
private const val HIGHLIGHTED = ":settings:fragment_args_key"
private const val HIGHLIGHT_ARGUMENTS = ":settings:show_fragment_args"

internal class ControlHost(private val app: ApolloApplication) {
    private val scope: CoroutineScope = MainScope()
    private var channel: MethodChannel? = null
    var phone: ControlledPhone? = null
        private set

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

    fun connected(service: ApolloAccessibilityService) {
        phone = service.control(app, scope)
        channel?.invokeMethod("changed", null)
    }

    fun disconnected(service: ApolloAccessibilityService) {
        val lost = phone?.takeIf { it.service === service } ?: return
        app.pilot.controlLost()
        lost.control.end(AndroidControlError.OFF)
        phone = null
        channel?.invokeMethod("changed", null)
    }

    fun end() {
        phone?.control?.finish(AndroidControlError.CLOSED)
    }

    /** Returns false if android control is off, and never answers then. */
    fun takePicture(reply: (ScreenPicture) -> Unit): Boolean {
        val control = phone?.control ?: return false
        control.pictures.take(reply)
        return true
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        when (call.method) {
            "state" -> reply.success(mapOf("enabled" to (phone != null)))

            "openAccessibilitySettings" -> open(app.accessibilitySettings(), reply)

            "openAppInfo" ->
                open(app.packageSettings(Settings.ACTION_APPLICATION_DETAILS_SETTINGS), reply)

            "perform" -> perform(call, reply)

            "describe" -> describe(requireNotNull(call.argument<String>("task")), reply)

            "end" -> {
                phone?.control?.end()
                reply.success(null)
            }

            else -> reply.notImplemented()
        }
    }

    private fun perform(call: MethodCall, reply: MethodChannel.Result) {
        val control = phone?.control
        when {
            control == null -> reply.send(ControlOutcome.Refused(AndroidControlError.OFF))

            // Skydive has the only finger.
            app.pilot.isOn -> reply.send(ControlOutcome.Refused(AndroidControlError.CLOSED))

            else -> control.perform(call, reply)
        }
    }

    private fun describe(task: String, reply: MethodChannel.Result) {
        val control = phone?.control.takeUnless { app.pilot.isOn } ?: return reply.success(null)
        control.describe(task) { screen -> reply.success(screen?.toMap()) }
    }

    private fun open(settings: Intent, reply: MethodChannel.Result) = try {
        app.startActivity(settings.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        reply.success(null)
    } catch (_: ActivityNotFoundException) {
        reply.error("unavailable", "Android has no such screen", null)
    }
}

private fun AndroidControl.perform(call: MethodCall, reply: MethodChannel.Result) {
    val order = try {
        ActionArguments(call.arguments as Map<*, *>).order()
    } catch (refusal: ActionRefused) {
        return reply.send(ControlOutcome.Refused(refusal.error, refusal.detail))
    }
    perform(order, reply::send)
}

private fun Context.accessibilitySettings(): Intent {
    val service = ComponentName(this, ApolloAccessibilityService::class.java).flattenToString()
    return Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
        .putExtra(HIGHLIGHTED, service)
        .putExtra(HIGHLIGHT_ARGUMENTS, bundleOf(HIGHLIGHTED to service))
}
