package io.jeph.apollo.attachments

import android.Manifest
import android.content.ActivityNotFoundException
import androidx.activity.result.contract.ActivityResultContracts
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.MethodChannel

internal class StoragePermission(activity: FragmentActivity) {
    private var pending: MethodChannel.Result? = null
    private val permission = activity.registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) { grants ->
        finish(grants[Manifest.permission.WRITE_EXTERNAL_STORAGE])
    }

    fun request(reply: MethodChannel.Result) {
        if (pending != null) return reply.failed()
        pending = reply
        try {
            permission.launch(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE))
        } catch (_: SecurityException) {
            finish(false)
        } catch (_: ActivityNotFoundException) {
            pending = null
            reply.failed()
        }
    }

    fun cancel() = finish(null)

    private fun finish(granted: Boolean?) {
        val reply = pending ?: return
        pending = null
        reply.success(granted)
    }
}
