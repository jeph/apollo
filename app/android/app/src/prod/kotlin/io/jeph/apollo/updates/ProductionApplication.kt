package io.jeph.apollo.updates

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.core.content.FileProvider
import androidx.core.net.toUri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.overlay.ApolloApplication
import java.io.File

class UpdateProvider : FileProvider()

internal class ProductionApplication :
    ApolloApplication(),
    UpdateHost.Factory {
    val updater by lazy { createUpdater(this) }

    override fun attachUpdates(activity: Activity, messenger: BinaryMessenger): UpdateHost =
        UpdateChannel(activity, updater, MethodChannel(messenger, "apollo/updates"))
}

private class UpdateChannel(
    private val activity: Activity,
    private val updater: Updater,
    private val channel: MethodChannel
) : UpdateHost {
    private var opening = false
    private val allowed get() = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
        activity.packageManager.canRequestPackageInstalls()

    init {
        channel.setMethodCallHandler(::handle)
        updater.changed = { channel.invokeMethod("changed", null) }
        updater.refreshSchedule()
    }

    override fun launch(intent: Intent) {
        if (intent.action != OPEN_UPDATES) return
        opening = true
        channel.invokeMethod("changed", null)
    }

    override fun dispose() {
        updater.changed = null
        channel.setMethodCallHandler(null)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> {
                result.success(updater.status(opening) + ("allowed" to allowed))
                opening = false
                return
            }

            "preferences" -> updater.configure(
                requireNotNull(call.argument<Boolean>("checks")),
                requireNotNull(call.argument<Boolean>("downloads"))
            )

            "check" -> updater.check()

            "download" -> updater.download()

            "permission" -> requestPermission()

            "install" -> if (allowed) {
                updater.prepareInstall(::showInstaller)
            } else {
                requestPermission()
            }

            else -> return result.notImplemented()
        }
        result.success(null)
    }

    private fun requestPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val packageUri = "package:${activity.packageName}".toUri()
        open(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, packageUri))
    }

    private fun showInstaller(file: File) {
        if (activity.isDestroyed || activity.isFinishing || !activity.hasWindowFocus()) return
        if (!allowed) {
            updater.report("Allow Apollo to install apps in Android settings, then try again.")
            return
        }
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", file)
        open(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        )
    }

    private fun open(intent: Intent) {
        try {
            activity.startActivity(intent)
        } catch (failure: ActivityNotFoundException) {
            Log.w("UpdateHost", "No activity for ${intent.action}", failure)
            updater.report("No Android app can handle this request.")
        } catch (failure: SecurityException) {
            Log.w("UpdateHost", "Android blocked ${intent.action}", failure)
            updater.report("Android blocked this request. Check your device restrictions.")
        }
    }
}
