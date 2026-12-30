package io.jeph.apollo.network

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.Settings
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.packageSettings
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal class LocalNetworkHost(private val app: ApolloApplication) {
    private val scope: CoroutineScope = MainScope()
    private var channel: MethodChannel? = null
    private val isAllowed
        get() = app.checkSelfPermission(Manifest.permission.ACCESS_LOCAL_NETWORK) ==
            PackageManager.PERMISSION_GRANTED

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "apollo/local-network").also {
            it.setMethodCallHandler(::handle)
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        when (call.method) {
            "request" -> request(call.arguments as String, reply)

            "openSettings" ->
                show(app.packageSettings(Settings.ACTION_APPLICATION_DETAILS_SETTINGS), reply)

            else -> reply.notImplemented()
        }
    }

    private fun request(host: String, reply: MethodChannel.Result) {
        if (isAllowed) return reply.success(true)
        val _ = scope.launch {
            val isLocal = withContext(Dispatchers.IO) { isOnLocalNetwork(host) }
            if (!isLocal) return@launch reply.success(true)
            val permission = Manifest.permission.ACCESS_LOCAL_NETWORK
            show(RequestPermission().createIntent(app, permission), reply)
        }
    }

    private fun show(prompt: Intent, reply: MethodChannel.Result) =
        app.assistant.request(prompt, reply) { isAllowed }
}
